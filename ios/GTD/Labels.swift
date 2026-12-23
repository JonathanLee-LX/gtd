import Foundation

enum Labels {
    static let timeZone = "Asia/Shanghai"
    static let contextTags = ["@电脑", "@出门", "@电话"]

    static func status(_ raw: String) -> String {
        TaskStatus(rawValue: raw)?.label ?? raw
    }

    static func priority(_ raw: String) -> String {
        TaskPriority(rawValue: raw)?.label ?? raw
    }

    static func source(_ raw: String?) -> String {
        switch raw {
        case "human": "人"
        case "mcp": "助手"
        case "ai": "AI"
        case nil: ""
        default: raw ?? ""
        }
    }

    static func todayYMD(now: Date = Date(), timeZone: String = Labels.timeZone) -> String {
        ymdFormatter(timeZone: timeZone).string(from: now)
    }

    static func date(fromYMD ymd: String, timeZone: String = Labels.timeZone) -> Date? {
        ymdFormatter(timeZone: timeZone).date(from: ymd)
    }

    private static func ymdFormatter(timeZone: String) -> DateFormatter {
        let formatter = DateFormatter()
        formatter.calendar = Calendar(identifier: .gregorian)
        formatter.locale = Locale(identifier: "en_US_POSIX")
        formatter.timeZone = TimeZone(identifier: timeZone) ?? .current
        formatter.dateFormat = "yyyy-MM-dd"
        formatter.isLenient = false
        return formatter
    }

    static func due(_ dueAt: String?, today: String = Labels.todayYMD()) -> String {
        guard let dueAt, !dueAt.isEmpty else { return "" }
        if dueAt < today { return "逾期 \(dueAt.suffix(5))" }
        if dueAt == today { return "今天" }
        return String(dueAt.suffix(5))
    }

    static func activityTime(_ iso: String) -> String {
        let parser = ISO8601DateFormatter()
        parser.formatOptions = [.withInternetDateTime, .withFractionalSeconds]
        let date = parser.date(from: iso) ?? ISO8601DateFormatter().date(from: iso)
        guard let date else { return iso }
        let formatter = DateFormatter()
        formatter.locale = Locale(identifier: "zh_CN")
        formatter.timeZone = TimeZone(identifier: timeZone)
        formatter.dateFormat = "M月d日 HH:mm"
        return formatter.string(from: date)
    }

    static func fileSize(_ bytes: Int?) -> String {
        guard let bytes else { return "" }
        if bytes < 1024 { return "\(bytes) B" }
        if bytes < 1024 * 1024 { return String(format: "%.1f KB", Double(bytes) / 1024) }
        return String(format: "%.1f MB", Double(bytes) / (1024 * 1024))
    }
}
