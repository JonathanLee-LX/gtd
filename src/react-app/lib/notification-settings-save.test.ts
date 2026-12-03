import { describe, expect, it } from "vitest";
import type { SaveNotificationSettingsInput } from "../../shared/schemas";
import { createSettingsSaver, type NotificationForm, type SavedNotificationSettings } from "./notification-settings-save";
import { ApiError } from "./session";

const form = (patch: Partial<NotificationForm> = {}): NotificationForm => ({
	enabled: true,
	digestTime: "09:00",
	tomorrowEnabled: false,
	tomorrowTime: "21:00",
	includeOverdue: true,
	timeZone: "Asia/Shanghai",
	...patch,
});

function conflict(current: SavedNotificationSettings) {
	return new ApiError("到期提醒已有更新的保存", 409, "conflict", { current });
}

function saved(body: SaveNotificationSettingsInput, updatedAt: string): SavedNotificationSettings {
	return {
		...body,
		updatedAt,
		subscriptionEndpoints: body.subscription ? [body.subscription.endpoint] : [],
	};
}

describe("notification settings save retries", () => {
	it("retries the latest form with the conflict version", async () => {
		let release: () => void = () => {};
		const gate = new Promise<void>((resolve) => {
			release = resolve;
		});
		const bodies: SaveNotificationSettingsInput[] = [];
		const save = async (body: SaveNotificationSettingsInput): Promise<SavedNotificationSettings> => {
			bodies.push({ ...body });
			if (bodies.length === 1) {
				await gate;
				throw conflict({
					...form({ digestTime: "09:00" }),
					updatedAt: "2026-10-16T00:30:01.000Z",
					subscriptionEndpoints: [],
				});
			}
			return saved(body, "2026-10-16T00:30:02.000Z");
		};
		const saver = createSettingsSaver({ save, maxAttempts: 3 });
		const opening = saver.submit(form({ digestTime: "09:00" }), undefined, 1);
		await Promise.resolve();
		const edited = saver.submit(form({ digestTime: "10:00" }), undefined, 2);
		release();
		const [first, second] = await Promise.all([opening, edited]);
		expect(first.state).toBe("saved");
		expect(second.state).toBe("saved");
		expect(bodies).toHaveLength(2);
		expect(bodies[0]?.digestTime).toBe("09:00");
		expect(bodies[1]).toMatchObject({ digestTime: "10:00", baseUpdatedAt: "2026-10-16T00:30:01.000Z" });
	});

	it("does not reset the attempt budget when every response is a 409", async () => {
		const bodies: SaveNotificationSettingsInput[] = [];
		const save = async (body: SaveNotificationSettingsInput): Promise<SavedNotificationSettings> => {
			bodies.push({ ...body });
			if (bodies.length > 6) throw new Error("budget was reset");
			throw conflict({
				...form({ digestTime: "08:00" }),
				updatedAt: `2026-10-16T00:30:0${bodies.length}.000Z`,
				subscriptionEndpoints: [],
			});
		};
		const outcome = await createSettingsSaver({ save, maxAttempts: 3 }).submit(
			form({ digestTime: "11:00" }),
			undefined,
			1,
		);
		expect(outcome).toEqual({ state: "failed", subscriptionPersisted: false });
		expect(bodies).toHaveLength(3);
		expect(bodies[1]?.baseUpdatedAt).toBe("2026-10-16T00:30:01.000Z");
		expect(bodies[2]?.baseUpdatedAt).toBe("2026-10-16T00:30:02.000Z");
		expect(bodies.every((body) => body.digestTime === "11:00")).toBe(true);
	});

	it("does not send another PUT when the conflict already matches this form but the subscription is missing", async () => {
		const sub = { endpoint: "https://fcm.googleapis.com/fcm/send/device", p256dh: "p", auth: "a" };
		let calls = 0;
		const save = async (body: SaveNotificationSettingsInput): Promise<SavedNotificationSettings> => {
			calls += 1;
			if (calls > 1) throw new Error("rewrote settings after a matching conflict");
			throw conflict({
				enabled: body.enabled,
				digestTime: body.digestTime,
				tomorrowEnabled: body.tomorrowEnabled,
				tomorrowTime: body.tomorrowTime,
				includeOverdue: body.includeOverdue,
				timeZone: body.timeZone,
				updatedAt: "2026-10-16T00:30:01.000Z",
				subscriptionEndpoints: [],
			});
		};
		const outcome = await createSettingsSaver({ save, maxAttempts: 3 }).submit(form(), sub, 1);
		expect(calls).toBe(1);
		expect(outcome).toEqual({ state: "saved", subscriptionPersisted: false });
	});

	it("does not retry a 401", async () => {
		let calls = 0;
		const save = async (): Promise<SavedNotificationSettings> => {
			calls += 1;
			throw new ApiError("请先登录", 401, "unauthorized");
		};
		const outcome = await createSettingsSaver({ save, maxAttempts: 3 }).submit(form(), undefined, 1);
		expect(outcome.state).toBe("failed");
		expect(calls).toBe(1);
	});
});
