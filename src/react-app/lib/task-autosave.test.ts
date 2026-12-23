// @vitest-environment happy-dom
import { QueryClient } from "@tanstack/react-query";
import { afterEach, beforeEach, describe, expect, it, vi } from "vitest";
import type { Task } from "../api";

const api = vi.hoisted(() => ({ updateTask: vi.fn(), tasks: vi.fn() }));
vi.mock("../api", () => ({ api }));
vi.mock("sonner", () => ({ toast: { error: vi.fn() } }));

import { toast } from "sonner";
import { ApiError } from "./session";
import { TaskAutosaveQueue, toApiPatch, toApiSeq } from "./task-autosave";
import { taskKeys } from "./task-query-keys";

function task(overrides: Partial<Task> = {}): Task {
	return {
		id: "t1",
		title: "原标题",
		notes: null,
		status: "inbox",
		priority: "none",
		dueAt: null,
		startAt: null,
		waitingOn: null,
		projectId: "inbox",
		projectName: "收件箱",
		parentId: null,
		source: "human",
		createdAt: "2026-10-09T00:00:00.000Z",
		updatedAt: "2026-10-09T00:00:00.000Z",
		completedAt: null,
		deletedAt: null,
		tags: [],
		...overrides,
	};
}

let qc: QueryClient;
let queue: TaskAutosaveQueue;

beforeEach(() => {
	vi.useFakeTimers();
	qc = new QueryClient();
	qc.setQueryData(taskKeys.list({}), { items: [task()], nextCursor: null });
	queue = new TaskAutosaveQueue(qc, { lifecycle: false });
	api.tasks.mockResolvedValue({ items: [task()], nextCursor: null });
	api.updateTask.mockImplementation(async (id: string, body: Record<string, unknown>) => ({
		task: { ...task({ id }), ...body },
	}));
});
afterEach(() => {
	queue.dispose();
	vi.clearAllMocks();
	vi.useRealTimers();
});

describe("TaskAutosaveQueue (#115)", () => {
	it("选择类字段立即保存（不等防抖）", () => {
		queue.edit(task(), { status: "next" });
		expect(api.updateTask).toHaveBeenCalledWith("t1", { status: "next" });
	});

	it("文本字段防抖 800ms，期间的改动合并", async () => {
		queue.edit(task(), { notes: "a" }, { debounce: true });
		await vi.advanceTimersByTimeAsync(500);
		queue.edit(task(), { notes: "ab" }, { debounce: true });
		await vi.advanceTimersByTimeAsync(799);
		expect(api.updateTask).not.toHaveBeenCalled();
		await vi.advanceTimersByTimeAsync(1);
		expect(api.updateTask).toHaveBeenCalledExactlyOnceWith("t1", { notes: "ab" });
	});

	it("标签按 tagIds 发送，乐观写进列表缓存", () => {
		const tag = { id: "g1", name: "@电脑" };
		queue.edit(task(), { tags: [tag] });
		expect(api.updateTask).toHaveBeenCalledWith("t1", { tagIds: ["g1"] });
		const cached = qc.getQueryData<{ items: Task[] }>(taskKeys.list({}))!.items[0]!;
		expect(cached.tags).toEqual([tag]);
		expect(toApiPatch({ tags: [] })).toEqual({ tagIds: [] });
		expect(toApiSeq({ tags: 1, title: 2 })).toEqual({ tagIds: 1, title: 2 });
		expect(toApiSeq({ tags: 1, tagIds: 4 })).toEqual({ tagIds: 4 });
	});

	it("删除后丢掉队列：防抖到点也不再发 PATCH", async () => {
		queue.edit(task(), { notes: "删前写的" }, { debounce: true });
		queue.discard("t1");
		await vi.advanceTimersByTimeAsync(1000);
		queue.flush("t1");
		expect(api.updateTask).not.toHaveBeenCalled();
		expect(queue.getSnapshot("t1").status).toBe("idle");
	});

	it("详情已关（没人看状态）时失败才 toast；状态留在 error，hasUnsaved 为真", async () => {
		api.updateTask.mockRejectedValueOnce(new Error("500"));
		queue.edit(task(), { priority: "p1" });
		await vi.advanceTimersByTimeAsync(0);
		expect(queue.getSnapshot("t1").status).toBe("error");
		expect(queue.hasUnsaved()).toBe(true);
		expect(toast.error).toHaveBeenCalledTimes(1);
		// 有人订阅（详情开着）时不 toast。
		const unsubscribe = queue.subscribe("t1", () => {});
		api.updateTask.mockRejectedValueOnce(new Error("500"));
		queue.retry("t1");
		await vi.advanceTimersByTimeAsync(0);
		expect(toast.error).toHaveBeenCalledTimes(1);
		unsubscribe();
		queue.retry("t1");
		await vi.advanceTimersByTimeAsync(0);
		expect(queue.getSnapshot("t1").status).toBe("saved");
		expect(queue.hasUnsaved()).toBe(false);
	});

	it("服务端把标题 trim 了：不会因为和发出去的值不同而反复保存", async () => {
		api.updateTask.mockImplementation(async (id: string, body: Record<string, unknown>) => ({
			task: { ...task({ id }), ...body, title: String(body.title).trim() },
		}));
		queue.edit(task(), { title: "新标题" });
		await vi.advanceTimersByTimeAsync(0);
		queue.observeServer(task({ title: "新标题" }));
		queue.edit(task({ title: "新标题" }), { title: "新标题" });
		await vi.advanceTimersByTimeAsync(1000);
		expect(api.updateTask).toHaveBeenCalledTimes(1);
	});

	it("keepalive 预算按所有在飞的 keepalive 累计：超出的那条不带 keepalive 发，额度释放后恢复", async () => {
		const pending: (() => void)[] = [];
		api.updateTask.mockImplementation(
			(id: string, body: Record<string, unknown>) =>
				new Promise((resolve) => pending.push(() => resolve({ task: { ...task({ id }), ...body } }))),
		);
		qc.setQueryData(taskKeys.list({}), {
			items: [task(), task({ id: "t2" }), task({ id: "t3" })],
			nextCursor: null,
		});
		const big = "汉".repeat(12000); // 36000 字节；两条加起来超 60KB
		queue.edit(task(), { notes: big }, { debounce: true });
		queue.edit(task({ id: "t2" }), { notes: big }, { debounce: true });
		queue.flushAll({ keepalive: true });
		const keepaliveFlags = () => api.updateTask.mock.calls.map((call) => Boolean(call[2]?.keepalive));
		expect(keepaliveFlags()).toEqual([true, false]);
		expect(queue.hasUnsaved("t2")).toBe(true);
		// 第一条结束、额度释放：下一条又能走 keepalive。
		pending.shift()!();
		await vi.advanceTimersByTimeAsync(0);
		queue.edit(task({ id: "t3" }), { notes: big }, { debounce: true });
		queue.flushAll({ keepalive: true });
		expect(keepaliveFlags()).toEqual([true, false, true]);
	});
});

describe("TaskAutosaveQueue keepalive dedup (#118)", () => {
	it("inFlight 期间连续多次 keepalive flush：相同增量只发一次；若返回成功，afterSettle 也不重发", async () => {
		const resolvers: Array<() => void> = [];
		api.updateTask.mockImplementation(
			(id: string, body: Record<string, unknown>) =>
				new Promise((resolve) =>
					resolvers.push(() => resolve({ task: { ...task({ id }), ...body } })),
				),
		);

		queue.edit(task(), { notes: "第一个请求" });
		queue.edit(task(), { title: "增量标题" }, { debounce: true });

		queue.flushAll({ keepalive: true });
		queue.flushAll({ keepalive: true });
		queue.flushAll({ keepalive: true });
		expect(api.updateTask).toHaveBeenCalledTimes(2);
		expect(api.updateTask).toHaveBeenNthCalledWith(1, "t1", { notes: "第一个请求" });
		expect(api.updateTask).toHaveBeenNthCalledWith(2, "t1", { title: "增量标题" }, { keepalive: true });

		// 增量 keepalive 先返回，随后第一个请求返回：不再发第三次重复 PATCH。
		resolvers[1]!();
		await vi.advanceTimersByTimeAsync(0);
		resolvers[0]!();
		await vi.advanceTimersByTimeAsync(0);
		expect(api.updateTask).toHaveBeenCalledTimes(2);
		expect(queue.getSnapshot("t1").status).toBe("saved");
	});

	it("增量 keepalive 先于主请求返回时，列表保留仍在飞字段的乐观值", async () => {
		const resolvers: Array<(body: Record<string, unknown>) => void> = [];
		api.updateTask.mockImplementation(
			(_id: string, body: Record<string, unknown>) =>
				new Promise((resolve) =>
					resolvers.push(() => resolve({ task: { ...task(), title: "原标题", notes: null, ...body } })),
				),
		);
		queue.edit(task(), { notes: "新备注" });
		queue.edit(task(), { title: "新标题" }, { debounce: true });
		queue.flushAll({ keepalive: true });
		expect(api.updateTask).toHaveBeenCalledTimes(2);

		resolvers[1]!({});
		await vi.advanceTimersByTimeAsync(0);
		const cached = qc.getQueryData<{ items: Task[] }>(taskKeys.list({}))!.items[0]!;
		expect(cached.title).toBe("新标题");
		expect(cached.notes).toBe("新备注");

		resolvers[0]!({});
		await vi.advanceTimersByTimeAsync(0);
		expect(api.updateTask).toHaveBeenCalledTimes(2);
	});

	it("keepalive 已标记的字段不会和新增字段绑在同一次 PATCH 里", async () => {
		const live = new TaskAutosaveQueue(qc, { lifecycle: true });
		api.updateTask.mockRejectedValue(new TypeError("Failed to fetch"));
		live.edit(task(), { title: "未保存标题" });
		await vi.advanceTimersByTimeAsync(0);
		const event = new Event("beforeunload", { cancelable: true });
		window.dispatchEvent(event);
		// 只排掉失败回调，不跑 setTimeout(0)：留页复位会清掉去重标记，这里要测的是标记还在时 send 只带新字段。
		for (let i = 0; i < 8; i++) await Promise.resolve();
		api.updateTask.mockClear();
		api.updateTask.mockResolvedValue({ task: task({ title: "未保存标题", notes: "新备注" }) });
		live.edit(task(), { notes: "新备注" }, { debounce: true });
		live.flushAll({ keepalive: true });
		const bodies = api.updateTask.mock.calls.map((call) => call[1] as Record<string, unknown>);
		expect(bodies.some((body) => body.notes === "新备注" && !("title" in body))).toBe(true);
		expect(bodies.some((body) => "title" in body && "notes" in body)).toBe(false);
		live.dispose();
	});

	it("beforeunload 留页且 keepalive 5xx 失败后，再次 pagehide 仍补发未成功字段", async () => {
		const live = new TaskAutosaveQueue(qc, { lifecycle: true });
		api.updateTask.mockRejectedValue(new ApiError("服务器忙", 503));
		live.edit(task(), { title: "未保存标题" });
		await vi.advanceTimersByTimeAsync(0);
		expect(live.getSnapshot("t1").status).toBe("error");

		const event = new Event("beforeunload", { cancelable: true });
		window.dispatchEvent(event);
		expect(event.defaultPrevented).toBe(true);
		await vi.advanceTimersByTimeAsync(0);

		api.updateTask.mockResolvedValue({ task: task({ title: "未保存标题" }) });
		window.dispatchEvent(new Event("pagehide"));
		await vi.advanceTimersByTimeAsync(0);
		expect(api.updateTask).toHaveBeenCalledWith("t1", { title: "未保存标题" }, { keepalive: true });
		expect(live.getSnapshot("t1").status).toBe("saved");
		live.dispose();
	});

	it("同一字段在飞时又改了再切后台：旧响应不能盖掉较新的值，队列会再发最新值", async () => {
		const resolvers: Array<() => void> = [];
		api.updateTask.mockImplementation(
			(id: string, body: Record<string, unknown>) =>
				new Promise((resolve) =>
					resolvers.push(() => resolve({ task: { ...task({ id }), title: "原标题", ...body } })),
				),
		);

		queue.edit(task(), { title: "标题 v1" });
		queue.edit(task(), { title: "标题 v2" }, { debounce: true });
		queue.flushAll({ keepalive: true });
		expect(api.updateTask).toHaveBeenNthCalledWith(1, "t1", { title: "标题 v1" });
		expect(api.updateTask).toHaveBeenNthCalledWith(2, "t1", { title: "标题 v2" }, { keepalive: true });
		expect(queue.pendingValues("t1").title).toBe("标题 v2");

		// keepalive 先成功：较新的标题还留在待发队列里，不能当成已经确认。
		resolvers[1]!();
		await vi.advanceTimersByTimeAsync(0);
		expect(queue.pendingValues("t1").title).toBe("标题 v2");

		// 更早的请求带着 v1 返回：不能写回，并且还要再发一次 v2，避免服务端停在旧值。
		resolvers[0]!();
		await vi.advanceTimersByTimeAsync(0);
		expect(api.updateTask).toHaveBeenCalledTimes(3);
		expect(api.updateTask).toHaveBeenNthCalledWith(3, "t1", { title: "标题 v2" });
		resolvers[2]!();
		await vi.advanceTimersByTimeAsync(0);

		expect(queue.getSnapshot("t1").status).toBe("saved");
		expect(queue.pendingValues("t1").title).toBeUndefined();
		expect(qc.getQueryData<{ items: Task[] }>(taskKeys.list({}))!.items[0]!.title).toBe("标题 v2");
	});

	it("inFlight 期间已发过 keepalive 后用户又改了新值：新值仍会发出", () => {
		api.updateTask.mockImplementation(() => new Promise(() => {}));
		queue.edit(task(), { notes: "在飞" });
		queue.edit(task(), { title: "标题 v1" }, { debounce: true });
		queue.flushAll({ keepalive: true });
		queue.edit(task(), { title: "标题 v2" }, { debounce: true });
		queue.flushAll({ keepalive: true });
		expect(api.updateTask).toHaveBeenCalledTimes(3);
		expect(api.updateTask).toHaveBeenNthCalledWith(2, "t1", { title: "标题 v1" }, { keepalive: true });
		expect(api.updateTask).toHaveBeenNthCalledWith(3, "t1", { title: "标题 v2" }, { keepalive: true });
	});
});
