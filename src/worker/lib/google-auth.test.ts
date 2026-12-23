import { describe, expect, it } from "vitest";
import { createTestDb } from "../test/db";
import { createAuth, type WorkerEnv } from "./auth";
import { isGoogleAuthEnabled, resolveGoogleAuth } from "./google-auth";

const ORIGIN = "https://gtd.livs.top";

describe("resolveGoogleAuth", () => {
	it("stays off unless both client id and secret are set", () => {
		expect(resolveGoogleAuth({})).toBeNull();
		expect(resolveGoogleAuth({ GOOGLE_CLIENT_ID: "id.apps.googleusercontent.com" })).toBeNull();
		expect(resolveGoogleAuth({ GOOGLE_CLIENT_SECRET: "secret" })).toBeNull();
		expect(isGoogleAuthEnabled({ GOOGLE_CLIENT_ID: "  ", GOOGLE_CLIENT_SECRET: "secret" })).toBe(false);
	});

	it("trims configured credentials", () => {
		expect(
			resolveGoogleAuth({
				GOOGLE_CLIENT_ID: " id.apps.googleusercontent.com ",
				GOOGLE_CLIENT_SECRET: " secret ",
			}),
		).toEqual({ clientId: "id.apps.googleusercontent.com", clientSecret: "secret" });
	});
});

describe("Google social sign-in", () => {
	function auth(extra: Partial<WorkerEnv> = {}) {
		const { db } = createTestDb();
		return createAuth(
			{
				BETTER_AUTH_SECRET: "test-secret-test-secret-test-secret-123",
				BETTER_AUTH_URL: ORIGIN,
				ALLOW_SIGNUP: "false",
				...extra,
			} as WorkerEnv,
			db as never,
			ORIGIN,
		);
	}

	it("starts the Google authorization redirect when credentials are configured", async () => {
		const res = await auth({
			GOOGLE_CLIENT_ID: "web-client.apps.googleusercontent.com",
			GOOGLE_CLIENT_SECRET: "web-secret",
		}).handler(
			new Request(`${ORIGIN}/api/auth/sign-in/social`, {
				method: "POST",
				headers: { "Content-Type": "application/json", Origin: ORIGIN },
				body: JSON.stringify({
					provider: "google",
					callbackURL: "/today",
					disableRedirect: true,
				}),
			}),
		);
		expect(res.status).toBe(200);
		const body = (await res.json()) as { url?: string; redirect?: boolean };
		expect(body.redirect).toBe(false);
		expect(body.url).toContain("accounts.google.com");
		expect(body.url).toContain("web-client.apps.googleusercontent.com");
		expect(body.url).toContain(encodeURIComponent(`${ORIGIN}/api/auth/callback/google`));
		// 默认把 OAuth state 存在库里，回调仍要带上这次响应写下的签名 state cookie。
		const cookies = res.headers.getSetCookie().join("\n");
		expect(cookies).toMatch(/better-auth\.state=/);
	});

	it("links Google to an unverified local email only while signup is closed", async () => {
		const closed = await auth({
			ALLOW_SIGNUP: "false",
			GOOGLE_CLIENT_ID: "web-client.apps.googleusercontent.com",
			GOOGLE_CLIENT_SECRET: "web-secret",
		}).$context;
		const open = await auth({
			ALLOW_SIGNUP: "true",
			GOOGLE_CLIENT_ID: "web-client.apps.googleusercontent.com",
			GOOGLE_CLIENT_SECRET: "web-secret",
		}).$context;
		expect(closed.options.account?.accountLinking?.requireLocalEmailVerified).toBe(false);
		expect(open.options.account?.accountLinking?.requireLocalEmailVerified).toBe(true);
	});

	it("rejects the Google callback when the state cookie is missing", async () => {
		const client = auth({
			GOOGLE_CLIENT_ID: "web-client.apps.googleusercontent.com",
			GOOGLE_CLIENT_SECRET: "web-secret",
		});
		const started = await client.handler(
			new Request(`${ORIGIN}/api/auth/sign-in/social`, {
				method: "POST",
				headers: { "Content-Type": "application/json", Origin: ORIGIN },
				body: JSON.stringify({
					provider: "google",
					callbackURL: "/today",
					errorCallbackURL: "/login?error=google",
					disableRedirect: true,
				}),
			}),
		);
		const body = (await started.json()) as { url?: string };
		const state = new URL(body.url ?? "").searchParams.get("state");
		expect(state).toBeTruthy();
		const callback = await client.handler(
			new Request(`${ORIGIN}/api/auth/callback/google?code=unused&state=${state}`, {
				headers: { Origin: ORIGIN },
			}),
		);
		expect(callback.status).toBeGreaterThanOrEqual(300);
		expect(callback.status).toBeLessThan(400);
		const location = callback.headers.get("location") ?? "";
		expect(location).toMatch(/error=/);
		expect(location).toMatch(/state/);
	});

	it("does not offer Google when credentials are missing", async () => {
		const res = await auth().handler(
			new Request(`${ORIGIN}/api/auth/sign-in/social`, {
				method: "POST",
				headers: { "Content-Type": "application/json", Origin: ORIGIN },
				body: JSON.stringify({ provider: "google", callbackURL: "/today", disableRedirect: true }),
			}),
		);
		expect(res.status).toBeGreaterThanOrEqual(400);
	});
});
