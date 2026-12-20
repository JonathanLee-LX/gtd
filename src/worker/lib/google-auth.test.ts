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
