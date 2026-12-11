import { describe, expect, it } from "vitest";
import { handleMcp, type McpEnv } from "./handler";

const env = {} as McpEnv;

describe("MCP handler GET /mcp", () => {
	it("returns 405 for SSE stream requests so clients do not reconnect-loop", async () => {
		const response = await handleMcp(
			new Request("https://gtd.livs.top/mcp", {
				method: "GET",
				headers: { Accept: "text/event-stream" },
			}),
			env,
		);
		expect(response.status).toBe(405);
		expect(response.headers.get("Allow")).toContain("POST");
	});

	it("still returns the info payload for plain browser GETs", async () => {
		const response = await handleMcp(
			new Request("https://gtd.livs.top/mcp", {
				method: "GET",
				headers: { Accept: "text/html" },
			}),
			env,
		);
		expect(response.status).toBe(200);
		const body = (await response.json()) as { name: string };
		expect(body.name).toBe("gtd");
	});
});
