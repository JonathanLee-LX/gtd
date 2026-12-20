export type GoogleAuthEnv = {
	GOOGLE_CLIENT_ID?: string;
	GOOGLE_CLIENT_SECRET?: string;
};

export type GoogleAuthConfig = {
	clientId: string;
	clientSecret: string;
};

/** Google 登录只在 Client ID 和 Secret 都配置时打开。缺一项就当没配，登录页不显示按钮。 */
export function resolveGoogleAuth(env: GoogleAuthEnv): GoogleAuthConfig | null {
	const clientId = env.GOOGLE_CLIENT_ID?.trim() ?? "";
	const clientSecret = env.GOOGLE_CLIENT_SECRET?.trim() ?? "";
	if (!clientId || !clientSecret) return null;
	return { clientId, clientSecret };
}

export function isGoogleAuthEnabled(env: GoogleAuthEnv): boolean {
	return resolveGoogleAuth(env) !== null;
}
