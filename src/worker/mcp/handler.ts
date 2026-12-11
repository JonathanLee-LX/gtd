import { createDb } from "../../db/client";
import { user } from "../../db/schema";
import { eq } from "drizzle-orm";
import type { WorkerEnv } from "../lib/auth";
import { userFromBearer } from "../services/tokens";
import { AppError } from "../lib/errors";
import type { AppDatabase } from "../../db/client";
import type { AttachmentBucket } from "../services/attachments";
import { callMcpTool, MCP_TOOLS, type McpToolOptions } from "./tools";

export type McpEnv = WorkerEnv & {
	UPLOADS?: AttachmentBucket;
};

type JsonRpc = {
	jsonrpc?: string;
	id?: string | number | null;
	method?: string;
	params?: Record<string, unknown>;
};

type AuthContext = { db: AppDatabase; userId: string };

function jsonRpcResult(id: string | number | null | undefined, result: unknown) {
	return { jsonrpc: "2.0", id: id ?? null, result };
}

function jsonRpcError(
	id: string | number | null | undefined,
	code: number,
	message: string,
) {
	return { jsonrpc: "2.0", id: id ?? null, error: { code, message } };
}

const AUTH_REQUIRED = "需要 Authorization: Bearer gtd_... Token";

async function authenticate(request: Request, env: WorkerEnv): Promise<AuthContext | null> {
	const header = request.headers.get("authorization");
	if (!header?.startsWith("Bearer ")) return null;
	const db = createDb(env.DB);
	const tokenUser = await userFromBearer(db, header.slice(7).trim());
	if (!tokenUser) return null;
	const rows = await db.select().from(user).where(eq(user.id, tokenUser.id)).limit(1);
	return rows[0] ? { db, userId: rows[0].id } : null;
}

async function handleOne(auth: AuthContext, body: JsonRpc, options?: McpToolOptions) {
	const id = body.id ?? null;
	const method = body.method ?? "";
	const isNotification = body.id === undefined;

	if (method === "initialize") {
		const requested =
			typeof body.params?.protocolVersion === "string"
				? body.params.protocolVersion
				: "2025-03-26";
		return jsonRpcResult(id, {
			protocolVersion: requested,
			capabilities: { tools: { listChanged: false } },
			serverInfo: { name: "gtd", version: "0.1.0" },
			instructions:
				"这是个人 GTD。先用 today_focus 看今天，再用 create_task / complete_task。dueAt 用 YYYY-MM-DD。写操作请带 idempotencyKey。",
		});
	}
	if (method === "notifications/initialized" || method === "notifications/cancelled") {
		return isNotification ? null : jsonRpcResult(id, {});
	}
	if (method === "ping") return jsonRpcResult(id, {});
	if (method === "tools/list") {
		return jsonRpcResult(id, { tools: MCP_TOOLS });
	}
	if (method === "resources/list") return jsonRpcResult(id, { resources: [] });
	if (method === "prompts/list") return jsonRpcResult(id, { prompts: [] });
	if (method === "tools/call") {
		const params = body.params ?? {};
		const name = String(params.name ?? "");
		const args =
			params.arguments && typeof params.arguments === "object"
				? (params.arguments as Record<string, unknown>)
				: {};
		try {
			const result = await callMcpTool(auth.db, auth.userId, name, args, options);
			return jsonRpcResult(id, {
				content: [{ type: "text", text: JSON.stringify(result, null, 2) }],
				structuredContent: result,
			});
		} catch (error) {
			const message =
				error instanceof AppError
					? error.message
					: error instanceof Error
						? error.message
						: "工具调用失败";
			return jsonRpcResult(id, {
				content: [{ type: "text", text: message }],
				isError: true,
			});
		}
	}
	return jsonRpcError(id, -32601, `未知方法: ${method}`);
}

export async function handleMcp(request: Request, env: McpEnv): Promise<Response> {
	const cors = {
		"Access-Control-Allow-Origin": "*",
		"Access-Control-Allow-Headers": "Authorization, Content-Type, MCP-Protocol-Version",
		"Access-Control-Allow-Methods": "GET, POST, OPTIONS",
	};
	if (request.method === "OPTIONS") {
		return new Response(null, { status: 204, headers: cors });
	}
	if (request.method === "GET") {
		// Streamable HTTP 客户端用 GET 开 SSE 长连接。本服务不提供服务端推送，
		// 规范要求此时回 405；若回一个立即结束的 200，Cursor 等客户端会
		// 以为连接断开并高频重连（实测约 109 次/分钟），刷满 Workers 配额。
		if (request.headers.get("accept")?.includes("text/event-stream")) {
			return new Response("Method Not Allowed", {
				status: 405,
				headers: { Allow: "POST, OPTIONS", ...cors },
			});
		}
		return new Response(
			JSON.stringify({
				name: "gtd",
				transport: "streamable-http",
				auth: "Bearer token created in Settings",
			}),
			{ status: 200, headers: { "content-type": "application/json", ...cors } },
		);
	}
	if (request.method !== "POST") {
		return new Response("Method Not Allowed", { status: 405, headers: cors });
	}

	let payload: unknown;
	try {
		payload = await request.json();
	} catch {
		return Response.json(
			jsonRpcError(null, -32700, "Invalid JSON"),
			{ status: 400, headers: cors },
		);
	}

	const auth = await authenticate(request, env);
	if (!auth) {
		if (Array.isArray(payload)) {
			return Response.json(
				payload.map((item) =>
					jsonRpcError((item as JsonRpc)?.id ?? null, -32001, AUTH_REQUIRED),
				),
				{ headers: cors },
			);
		}
		return Response.json(
			jsonRpcError((payload as JsonRpc)?.id ?? null, -32001, AUTH_REQUIRED),
			{ headers: cors },
		);
	}

	const toolOptions: McpToolOptions = { bucket: env.UPLOADS };
	if (Array.isArray(payload)) {
		const results = [];
		for (const item of payload) {
			const result = await handleOne(auth, item as JsonRpc, toolOptions);
			if (result) results.push(result);
		}
		return Response.json(results, { headers: cors });
	}

	const result = await handleOne(auth, payload as JsonRpc, toolOptions);
	if (!result) return new Response(null, { status: 202, headers: cors });
	return Response.json(result, { headers: cors });
}
