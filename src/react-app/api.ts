import type { TaskDraft, TaskPriority, TaskStatus, UpdateProjectInput } from "../shared/schemas";
import { ApiError } from "./lib/session";

export { ApiError } from "./lib/session";

export type Tag = { id: string; name: string };
export type TagItem = Tag & { createdAt?: string; taskCount: number };

export type Project = {
	id: string;
	name: string;
	color: string | null;
	isInbox: boolean;
	archivedAt: string | null;
	sortOrder: number;
};

export type Task = {
	id: string;
	title: string;
	notes: string | null;
	status: TaskStatus;
	priority: TaskPriority;
	dueAt: string | null;
	startAt: string | null;
	waitingOn: string | null;
	projectId: string;
	projectName: string;
	parentId: string | null;
	/** 服务端按入口写入；乐观新建的临时行为 null（#90）。 */
	source: string | null;
	createdAt: string;
	updatedAt: string;
	completedAt: string | null;
	deletedAt: string | null;
	tags: Tag[];
};

export type Activity = {
	id: string;
	actorType: string;
	action: string;
	summary: string;
	createdAt: string;
};

export type Attachment = {
	id: string;
	taskId: string;
	kind: "image" | "file";
	fileName: string | null;
	mime: string | null;
	size: number | null;
	/** 同源代理地址：`<img src>` / 新标签打开；加 `?download=1` 强制下载。 */
	contentUrl: string;
	createdAt: string;
};

export type AttachmentUsage = { count: number; bytes: number };

export type AttachmentUploadTicket = {
	uploadId: string;
	uploadUrl: string;
	headers: Record<string, string>;
	kind: "image" | "file";
	expiresAt: string;
};

export type Me = { user: { id: string; email: string; name: string }; source: string };

type RequestOptions = RequestInit & { timeoutMs?: number };

async function request<T>(path: string, init: RequestOptions = {}): Promise<T> {
	const { timeoutMs, ...fetchInit } = init;
	const headers = new Headers(fetchInit.headers);
	if (fetchInit.body && !headers.has("Content-Type")) {
		headers.set("Content-Type", "application/json");
	}
	const run = async (signal?: AbortSignal) => {
		const response = await fetch(path, {
			credentials: "include",
			...fetchInit,
			...(signal ? { signal } : {}),
			headers,
		});
		const data = (await response.json().catch(() => ({}))) as T & {
			message?: string;
			error?: string;
		};
		if (!response.ok) {
			throw new ApiError(
				data.message || data.error || `请求失败 (${response.status})`,
				response.status,
				data.error,
				data,
			);
		}
		return data;
	};
	if (timeoutMs === undefined) return run();
	const controller = new AbortController();
	let timer: ReturnType<typeof setTimeout> | undefined;
	const work = run(controller.signal);
	// 防止超时后底层 fetch 因 abort 或延迟失败触发 unhandledRejection。
	work.catch(() => {});
	try {
		return await Promise.race([
			work,
			new Promise<never>((_, reject) => {
				timer = setTimeout(() => {
					reject(new Error("请求超时"));
					controller.abort();
				}, timeoutMs);
			}),
		]);
	} finally {
		if (timer !== undefined) clearTimeout(timer);
	}
}

export const api = {
	me: () => request<Me>("/api/me"),
	health: () =>
		request<{ ok: boolean; signupEnabled: boolean; passkeyRpId?: string; googleEnabled?: boolean }>(
			"/api/health",
		),
	signIn: (email: string, password: string) =>
		request("/api/auth/sign-in/email", {
			method: "POST",
			body: JSON.stringify({ email, password }),
		}),
	signUp: (name: string, email: string, password: string) =>
		request("/api/auth/sign-up/email", {
			method: "POST",
			body: JSON.stringify({ name, email, password }),
		}),
	// Better Auth requires a JSON request body for sign-out; an empty POST gets 415.
	signOut: (opts?: { timeoutMs?: number }) =>
		request("/api/auth/sign-out", { method: "POST", body: JSON.stringify({}), ...opts }),
	projects: () => request<{ items: Project[] }>("/api/projects"),
	createProject: (name: string) =>
		request<{ project: Project }>("/api/projects", {
			method: "POST",
			body: JSON.stringify({ name }),
		}),
	updateProject: (id: string, body: UpdateProjectInput) =>
		request<{ project: Project }>(`/api/projects/${id}`, {
			method: "PATCH",
			body: JSON.stringify(body),
		}),
	deleteProject: (id: string) =>
		request(`/api/projects/${id}`, { method: "DELETE" }),
	tasks: (query: Record<string, string | undefined>) => {
		const params = new URLSearchParams();
		for (const [key, value] of Object.entries(query)) {
			if (value) params.set(key, value);
		}
		const suffix = params.size ? `?${params}` : "";
		return request<{ items: Task[]; nextCursor: string | null }>(`/api/tasks${suffix}`);
	},
	focus: () => request<{ today: string; items: Task[] }>("/api/tasks/focus"),
	taskActivity: (id: string) =>
		request<{ items: Activity[] }>(`/api/tasks/${id}/activity`),
	getTask: (id: string) => request<{ task: Task }>(`/api/tasks/${encodeURIComponent(id)}`),
	createTask: (body: Record<string, unknown>) =>
		request<{ task: Task }>("/api/tasks", { method: "POST", body: JSON.stringify(body) }),
	/** #115：`keepalive` 用于 pagehide / 切到后台时提交未保存的改动（页面关掉请求也会发完）。 */
	updateTask: (id: string, body: Record<string, unknown>, opts?: { keepalive?: boolean }) =>
		request<{ task: Task }>(`/api/tasks/${id}`, {
			method: "PATCH",
			body: JSON.stringify(body),
			...(opts?.keepalive ? { keepalive: true } : {}),
		}),
	completeTask: (id: string) =>
		request<{ task: Task }>(`/api/tasks/${id}/complete`, { method: "POST" }),
	nudgeWaiting: (id: string) =>
		request<{ task: Task }>(`/api/tasks/${id}/nudge`, { method: "POST" }),
	processInbox: (
		id: string,
		body: { action: "next" | "waiting" | "someday" | "discard"; waitingOn?: string; projectId?: string },
	) =>
		request<{ task: Task }>(`/api/tasks/${id}/process-inbox`, {
			method: "POST",
			body: JSON.stringify(body),
		}),
	deleteTask: (id: string) =>
		request<{ ok: true }>(`/api/tasks/${id}`, { method: "DELETE" }),
	deletedTasks: () => request<{ items: Task[] }>("/api/tasks/deleted"),
	restoreTask: (id: string) =>
		request<{ task: Task }>(`/api/tasks/${id}/restore`, { method: "POST" }),
	taskAttachments: (taskId: string) =>
		request<{ items: Attachment[]; usage: AttachmentUsage }>(
			`/api/tasks/${encodeURIComponent(taskId)}/attachments`,
		),
	requestAttachmentUpload: (
		taskId: string,
		body: { fileName: string; size: number; mime: string },
	) =>
		request<AttachmentUploadTicket>(
			`/api/tasks/${encodeURIComponent(taskId)}/attachments/uploads`,
			{ method: "POST", body: JSON.stringify(body) },
		),
	confirmAttachmentUpload: (taskId: string, uploadId: string) =>
		request<{ attachment: Attachment }>(
			`/api/tasks/${encodeURIComponent(taskId)}/attachments/uploads/${encodeURIComponent(uploadId)}/confirm`,
			{ method: "POST" },
		),
	deleteAttachment: (taskId: string, attachmentId: string) =>
		request<{ ok: true }>(
			`/api/tasks/${encodeURIComponent(taskId)}/attachments/${encodeURIComponent(attachmentId)}`,
			{ method: "DELETE" },
		),
	tags: () => request<{ items: TagItem[] }>("/api/tags"),
	createTag: (name: string) =>
		request<{ tag: Tag }>("/api/tags", {
			method: "POST",
			body: JSON.stringify({ name }),
		}),
	deleteTag: (id: string) =>
		request<{ ok: true }>(`/api/tags/${encodeURIComponent(id)}`, {
			method: "DELETE",
		}),
	tokens: () =>
		request<{
			items: {
				id: string;
				name: string;
				prefix: string;
				createdAt: string;
				revokedAt: string | null;
				lastUsedAt: string | null;
			}[];
		}>("/api/tokens"),
	createToken: (name: string) =>
		request<{ id: string; name: string; token: string; prefix: string; createdAt: string }>(
			"/api/tokens",
			{ method: "POST", body: JSON.stringify({ name }) },
		),
	revokeToken: (id: string) => request(`/api/tokens/${id}`, { method: "DELETE" }),
	parseAi: (text: string) =>
		request<{ tasks: TaskDraft[] }>("/api/ai/parse", {
			method: "POST",
			body: JSON.stringify({ text }),
		}),
	commitAi: (draft: TaskDraft) =>
		request<{ task: Task }>("/api/ai/commit", {
			method: "POST",
			body: JSON.stringify(draft),
		}),
	notificationSettings: () => request<NotificationSettings>("/api/notifications"),
	saveNotificationSettings: (body: SaveNotificationSettings, opts?: { timeoutMs?: number }) =>
		request<NotificationSettings>("/api/notifications", {
			method: "PUT",
			body: JSON.stringify(body),
			...opts,
		}),
	upsertPushSubscription: (body: PushSubscriptionKeys, opts?: { timeoutMs?: number }) =>
		request<{ subscriptionCount: number }>("/api/notifications/subscription", {
			method: "POST",
			body: JSON.stringify(body),
			...opts,
		}),
	deletePushSubscription: (endpoint: string, opts?: { timeoutMs?: number }) =>
		request<{ subscriptionCount: number; deleted: boolean }>("/api/notifications/subscription", {
			method: "DELETE",
			body: JSON.stringify({ endpoint }),
			...opts,
		}),
	testNotification: (endpoint: string) =>
		request<{ ok: boolean }>("/api/notifications/test", {
			method: "POST",
			body: JSON.stringify({ endpoint }),
		}),
};

export type PushSubscriptionKeys = {
	endpoint: string;
	p256dh: string;
	auth: string;
};

export type NotificationSettings = {
	enabled: boolean;
	digestTime: string;
	tomorrowEnabled: boolean;
	tomorrowTime: string;
	includeOverdue: boolean;
	timeZone: string;
	saved: boolean;
	subscriptionCount: number;
	subscriptionEndpoints?: string[];
	vapidPublicKey: string | null;
	/** 服务端这一行的 updated_at。没有行时为 null。 */
	updatedAt?: string | null;
};

export type SaveNotificationSettings = {
	enabled: boolean;
	digestTime: string;
	tomorrowEnabled: boolean;
	tomorrowTime: string;
	includeOverdue: boolean;
	timeZone: string;
	subscription?: PushSubscriptionKeys;
	/** 这次修改基于的服务端版本。null 表示认为还没有保存过。 */
	baseUpdatedAt?: string | null;
};
