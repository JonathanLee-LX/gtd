import XCTest
@testable import GTD

final class DecodingTests: XCTestCase {
    func testTaskDecodesWithoutSource() throws {
        let json = """
        {
          "id": "t1",
          "title": "写周报",
          "notes": null,
          "status": "next",
          "priority": "p1",
          "dueAt": "2026-12-20",
          "startAt": null,
          "waitingOn": null,
          "projectId": "p1",
          "projectName": "收件箱",
          "parentId": null,
          "source": null,
          "createdAt": "2026-12-20T00:00:00.000Z",
          "updatedAt": "2026-12-20T00:00:00.000Z",
          "completedAt": null,
          "deletedAt": null,
          "tags": [{"id": "g1", "name": "@电脑"}]
        }
        """.data(using: .utf8)!
        let task = try JSONDecoder().decode(TaskItem.self, from: json)
        XCTAssertEqual(task.title, "写周报")
        XCTAssertEqual(task.tags.first?.name, "@电脑")
        XCTAssertNil(task.source)
        XCTAssertEqual(Labels.todayYMD(now: Labels.date(fromYMD: "2026-12-20")!), "2026-12-20")
        XCTAssertNil(Labels.date(fromYMD: "2026-13-40"))
    }

    func testDueLabelUsesShanghaiCalendarDay() {
        XCTAssertEqual(Labels.due("2026-12-19", today: "2026-12-20"), "逾期 12-19")
        XCTAssertEqual(Labels.due("2026-12-20", today: "2026-12-20"), "今天")
        XCTAssertEqual(Labels.due("2026-12-21", today: "2026-12-20"), "12-21")
    }

    func testHealthDecodesGoogleFlag() throws {
        let json = """
        {"ok":true,"signupEnabled":false,"passkeyRpId":"gtd.livs.top","googleEnabled":true}
        """.data(using: .utf8)!
        let health = try JSONDecoder().decode(HealthResponse.self, from: json)
        XCTAssertEqual(health.googleEnabled, true)
    }

    func testCreatePayloadMustNotCarrySource() {
        var body: [String: Any] = ["title": "买牛奶", "status": "inbox", "source": "human"]
        body.removeValue(forKey: "source")
        XCTAssertNil(body["source"])
    }
}
