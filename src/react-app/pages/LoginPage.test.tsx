// @vitest-environment happy-dom
/** #101：登录页挂载时清掉客户端会话（查询缓存 + 收件箱 id 提示）；#82 已登录直接进工作台不变。 */
import { QueryClient, QueryClientProvider } from "@tanstack/react-query";
import { act, cleanup, fireEvent, render, screen } from "@testing-library/react";
import { MemoryRouter, Route, Routes } from "react-router-dom";
import { afterEach, beforeEach, describe, expect, it, vi } from "vitest";
import { LEGACY_INBOX_PROJECT_ID_KEY } from "../lib/client-session";

const writeInboxHint = (id: string) => localStorage.setItem(LEGACY_INBOX_PROJECT_ID_KEY, id);
const readInboxHint = () => localStorage.getItem(LEGACY_INBOX_PROJECT_ID_KEY);
import { readSkeletonCount, writeSkeletonCount } from "../lib/skeleton";
import { LoginPage } from "./LoginPage";

let meStatus = 401;
const ME = { user: { id: "u2", email: "next@example.com", name: "Next" }, source: "human" };

beforeEach(() => {
	localStorage.clear();
	vi.stubGlobal(
		"matchMedia",
		vi.fn((query: string) => ({ matches: false, media: query, addEventListener: () => {}, removeEventListener: () => {} })),
	);
	vi.stubGlobal(
		"fetch",
		vi.fn(async (input: RequestInfo | URL) => {
			const path = String(input);
			const json = (status: number, body: unknown) =>
				new Response(JSON.stringify(body), { status, headers: { "Content-Type": "application/json" } });
			if (path === "/api/me") return meStatus === 200 ? json(200, ME) : json(meStatus, { error: "unauthorized" });
			if (path === "/api/health") return json(200, { ok: true, signupEnabled: false, googleEnabled: false });
			return json(404, {});
		}),
	);
});
afterEach(() => {
	cleanup();
	vi.unstubAllGlobals();
});

function renderLogin(client: QueryClient) {
	return render(
		<QueryClientProvider client={client}>
			<MemoryRouter initialEntries={["/login"]}>
				<Routes>
					<Route path="/login" element={<LoginPage />} />
					<Route path="/today" element={<p>工作台</p>} />
				</Routes>
			</MemoryRouter>
		</QueryClientProvider>,
	);
}

async function flush() {
	for (let i = 0; i < 5; i++) await Promise.resolve();
	await new Promise((r) => setTimeout(r, 0));
}

describe("LoginPage clears the client session (#101)", () => {
	it("clears the inbox id hint and the previous user's query cache on mount", async () => {
		meStatus = 401;
		writeInboxHint("previous-user-inbox");
		writeSkeletonCount(["settings", "passkeys"], 2);
		localStorage.setItem("theme", "dark");
		const client = new QueryClient();
		client.setQueryData(["me"], { user: { id: "u1", email: "prev@example.com", name: "Prev" } });
		client.setQueryData(["tasks", "list", { projectId: "previous-user-inbox" }], { items: [] });
		renderLogin(client);
		await act(flush);
		expect(readInboxHint()).toBeNull();
		expect(readSkeletonCount(["settings", "passkeys"])).toBeNull();
		expect(localStorage.getItem("theme")).toBe("dark");
		expect(client.getQueryData(["me"])).toBeUndefined();
		expect(client.getQueryData(["tasks", "list", { projectId: "previous-user-inbox" }])).toBeUndefined();
		expect(screen.queryByText("工作台")).toBeNull();
	});

	it("#82: with an active session it still goes straight to /today, seeding [\"me\"]", async () => {
		meStatus = 200;
		writeInboxHint("stale");
		const client = new QueryClient();
		renderLogin(client);
		await act(flush);
		expect(screen.getByText("工作台")).toBeTruthy();
		expect(readInboxHint()).toBeNull();
		expect(client.getQueryData(["me"])).toEqual(ME);
	});

	it("shows Google sign-in even before the server has credentials", async () => {
		meStatus = 401;
		const client = new QueryClient();
		renderLogin(client);
		await act(flush);
		expect(screen.getByRole("button", { name: "用 Google 登录" })).toBeTruthy();
		expect(screen.queryByRole("button", { name: "用邮箱登录" })).toBeNull();
		expect(screen.queryByLabelText("邮箱")).toBeNull();
		fireEvent.click(screen.getByRole("button", { name: "使用邮箱登录" }));
		expect(screen.getByLabelText("邮箱")).toBeTruthy();
		expect(screen.getByRole("button", { name: "用邮箱登录" })).toBeTruthy();
	});

	it("still shows Google sign-in when health says it is configured", async () => {
		meStatus = 401;
		vi.stubGlobal(
			"fetch",
			vi.fn(async (input: RequestInfo | URL) => {
				const path = String(input);
				const json = (status: number, body: unknown) =>
					new Response(JSON.stringify(body), { status, headers: { "Content-Type": "application/json" } });
				if (path === "/api/me") return json(401, { error: "unauthorized" });
				if (path === "/api/health") return json(200, { ok: true, signupEnabled: false, googleEnabled: true });
				return json(404, {});
			}),
		);
		const client = new QueryClient();
		renderLogin(client);
		await act(flush);
		expect(screen.getByRole("button", { name: "用 Google 登录" })).toBeTruthy();
	});
});
