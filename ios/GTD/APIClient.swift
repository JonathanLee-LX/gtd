import Foundation

enum APIClientError: LocalizedError {
    case unauthorized
    case server(String, Int)
    case transport(String)

    var errorDescription: String? {
        switch self {
        case .unauthorized: "请先登录"
        case .server(let message, _): message
        case .transport(let message): message
        }
    }

    var isUnauthorized: Bool {
        if case .unauthorized = self { return true }
        if case .server(_, let status) = self { return status == 401 }
        return false
    }

    var isNotFound: Bool {
        if case .server(_, let status) = self { return status == 404 }
        return false
    }
}

actor APIClient {
    private(set) var baseURL: URL
    private let session: URLSession
    private let decoder = JSONDecoder()

    init(baseURL: URL) {
        self.baseURL = baseURL
        let config = URLSessionConfiguration.default
        config.httpCookieStorage = .shared
        config.httpCookieAcceptPolicy = .always
        config.httpShouldSetCookies = true
        config.timeoutIntervalForRequest = 30
        self.session = URLSession(configuration: config)
    }

    func setBaseURL(_ url: URL) {
        baseURL = url
    }

    func clearCookies() {
        guard let host = baseURL.host else { return }
        let storage = HTTPCookieStorage.shared
        storage.cookies?.filter { cookie in
            cookie.domain == host || cookie.domain == ".\(host)" || host.hasSuffix(cookie.domain)
        }.forEach { storage.deleteCookie($0) }
    }

    func health() async throws -> HealthResponse {
        try await get("/api/health")
    }

    func me() async throws -> MeResponse {
        try await get("/api/me")
    }

    func signIn(email: String, password: String) async throws {
        try await sendVoid("/api/auth/sign-in/email", method: "POST", json: [
            "email": email,
            "password": password,
        ])
    }

    func signUp(name: String, email: String, password: String) async throws {
        try await sendVoid("/api/auth/sign-up/email", method: "POST", json: [
            "name": name,
            "email": email,
            "password": password,
        ])
    }

    func signOut() async throws {
        try await sendVoid("/api/auth/sign-out", method: "POST", json: [:])
    }

    func googleAuthorizationURL() async throws -> URL {
        let start: SocialSignInStart = try await send("/api/auth/sign-in/social", method: "POST", json: [
            "provider": "google",
            "callbackURL": "/today",
            "errorCallbackURL": "/login?error=google",
            "disableRedirect": true,
        ])
        guard let url = URL(string: start.url) else {
            throw APIClientError.server("Google 登录地址无效", 0)
        }
        return url
    }

    func adoptCookies(_ cookies: [HTTPCookie]) {
        let storage = HTTPCookieStorage.shared
        for cookie in cookies {
            storage.setCookie(cookie)
        }
    }

    func projects() async throws -> [Project] {
        let page: ItemList<Project> = try await get("/api/projects")
        return page.items
    }

    func createProject(name: String) async throws -> Project {
        let envelope: ProjectEnvelope = try await send("/api/projects", method: "POST", json: ["name": name])
        return envelope.project
    }

    func updateProject(id: String, body: [String: Any]) async throws -> Project {
        let envelope: ProjectEnvelope = try await send("/api/projects/\(id)", method: "PATCH", json: body)
        return envelope.project
    }

    func deleteProject(id: String) async throws {
        try await sendVoid("/api/projects/\(id)", method: "DELETE")
    }

    func focus(timeZone: String = Labels.timeZone) async throws -> FocusPage {
        try await get("/api/tasks/focus", query: ["tz": timeZone])
    }

    func tasks(query: [String: String] = [:]) async throws -> [TaskItem] {
        var items: [TaskItem] = []
        var cursor: String?
        repeat {
            var pageQuery = query
            pageQuery["limit"] = "100"
            if let cursor { pageQuery["cursor"] = cursor }
            let page: TaskPage = try await get("/api/tasks", query: pageQuery)
            items.append(contentsOf: page.items)
            cursor = page.nextCursor
        } while cursor != nil
        return items
    }

    func task(id: String) async throws -> TaskItem {
        let envelope: TaskEnvelope = try await get("/api/tasks/\(id)")
        return envelope.task
    }

    func createTask(_ body: [String: Any]) async throws -> TaskItem {
        var payload = body
        payload.removeValue(forKey: "source")
        let envelope: TaskEnvelope = try await send("/api/tasks", method: "POST", json: payload)
        return envelope.task
    }

    func updateTask(id: String, body: [String: Any]) async throws -> TaskItem {
        var payload = body
        payload.removeValue(forKey: "source")
        let envelope: TaskEnvelope = try await send("/api/tasks/\(id)", method: "PATCH", json: payload)
        return envelope.task
    }

    func completeTask(id: String) async throws -> TaskItem {
        let envelope: TaskEnvelope = try await send("/api/tasks/\(id)/complete", method: "POST", json: [:])
        return envelope.task
    }

    func nudgeWaiting(id: String) async throws -> TaskItem {
        let envelope: TaskEnvelope = try await send("/api/tasks/\(id)/nudge", method: "POST", json: [:])
        return envelope.task
    }

    func processInbox(id: String, action: InboxAction, waitingOn: String? = nil, projectId: String? = nil) async throws -> TaskItem {
        var body: [String: Any] = ["action": action.rawValue]
        if let waitingOn { body["waitingOn"] = waitingOn }
        if let projectId { body["projectId"] = projectId }
        let envelope: TaskEnvelope = try await send("/api/tasks/\(id)/process-inbox", method: "POST", json: body)
        return envelope.task
    }

    func deleteTask(id: String) async throws {
        try await sendVoid("/api/tasks/\(id)", method: "DELETE")
    }

    func deletedTasks() async throws -> [TaskItem] {
        let page: ItemList<TaskItem> = try await get("/api/tasks/deleted")
        return page.items
    }

    func restoreTask(id: String) async throws -> TaskItem {
        let envelope: TaskEnvelope = try await send("/api/tasks/\(id)/restore", method: "POST", json: [:])
        return envelope.task
    }

    func activity(taskId: String) async throws -> [ActivityItem] {
        let page: ItemList<ActivityItem> = try await get("/api/tasks/\(taskId)/activity")
        return page.items
    }

    func attachments(taskId: String) async throws -> AttachmentListResponse {
        try await get("/api/tasks/\(taskId)/attachments")
    }

    func uploadAttachment(taskId: String, fileName: String, mime: String, data: Data) async throws -> AttachmentItem {
        let ticket: UploadTicket = try await send(
            "/api/tasks/\(taskId)/attachments/uploads",
            method: "POST",
            json: ["fileName": fileName, "size": data.count, "mime": mime]
        )
        var request = URLRequest(url: resolve(ticket.uploadUrl))
        request.httpMethod = "PUT"
        request.httpBody = data
        for (key, value) in ticket.headers {
            request.setValue(value, forHTTPHeaderField: key)
        }
        applyOrigin(&request)
        let (_, response) = try await session.data(for: request)
        try throwIfNeeded(response: response, data: Data())
        let envelope: AttachmentEnvelope = try await send(
            "/api/tasks/\(taskId)/attachments/uploads/\(ticket.uploadId)/confirm",
            method: "POST",
            json: [:]
        )
        return envelope.attachment
    }

    func deleteAttachment(taskId: String, attachmentId: String) async throws {
        try await sendVoid("/api/tasks/\(taskId)/attachments/\(attachmentId)", method: "DELETE")
    }

    func attachmentData(path: String) async throws -> Data {
        var request = URLRequest(url: resolve(path))
        applyOrigin(&request)
        let (data, response) = try await session.data(for: request)
        try throwIfNeeded(response: response, data: data, decodeJSON: false)
        return data
    }

    func tags() async throws -> [Tag] {
        let page: ItemList<Tag> = try await get("/api/tags")
        return page.items
    }

    func createTag(name: String) async throws -> Tag {
        let envelope: TagEnvelope = try await send("/api/tags", method: "POST", json: ["name": name])
        return envelope.tag
    }

    func tokens() async throws -> [APIToken] {
        let page: ItemList<APIToken> = try await get("/api/tokens")
        return page.items
    }

    func createToken(name: String) async throws -> CreatedToken {
        try await send("/api/tokens", method: "POST", json: ["name": name])
    }

    func revokeToken(id: String) async throws {
        try await sendVoid("/api/tokens/\(id)", method: "DELETE")
    }

    func parseAI(text: String) async throws -> [TaskDraft] {
        let page: DraftList = try await send("/api/ai/parse", method: "POST", json: [
            "text": text,
            "tz": Labels.timeZone,
        ])
        return page.tasks
    }

    func commitAI(_ draft: TaskDraft, projectId: String?) async throws -> TaskItem {
        var body: [String: Any] = [
            "title": draft.title,
            "notes": draft.notes as Any,
            "status": draft.status,
            "priority": draft.priority,
            "dueAt": draft.dueAt as Any,
            "waitingOn": draft.waitingOn as Any,
            "tagNames": draft.tagNames,
        ]
        if let projectId { body["projectId"] = projectId }
        let envelope: TaskEnvelope = try await send("/api/ai/commit", method: "POST", json: body)
        return envelope.task
    }

    func notificationSettings() async throws -> NotificationSettings {
        try await get("/api/notifications")
    }

    func saveNotificationSettings(_ settings: NotificationSettings) async throws -> NotificationSettings {
        try await send("/api/notifications", method: "PUT", json: [
            "enabled": settings.enabled,
            "digestTime": settings.digestTime,
            "tomorrowEnabled": settings.tomorrowEnabled,
            "tomorrowTime": settings.tomorrowTime,
            "includeOverdue": settings.includeOverdue,
            "timeZone": settings.timeZone,
        ])
    }

    private func get<T: Decodable>(_ path: String, query: [String: String] = [:]) async throws -> T {
        try await send(path, method: "GET", query: query)
    }

    private func send<T: Decodable>(
        _ path: String,
        method: String,
        query: [String: String] = [:],
        json: [String: Any]? = nil
    ) async throws -> T {
        let (data, response) = try await perform(path, method: method, query: query, json: json)
        try throwIfNeeded(response: response, data: data)
        do {
            return try decoder.decode(T.self, from: data)
        } catch {
            throw APIClientError.server("响应无法解析", (response as? HTTPURLResponse)?.statusCode ?? 0)
        }
    }

    private func sendVoid(
        _ path: String,
        method: String,
        query: [String: String] = [:],
        json: [String: Any]? = nil
    ) async throws {
        let (data, response) = try await perform(path, method: method, query: query, json: json)
        try throwIfNeeded(response: response, data: data)
    }

    private func perform(
        _ path: String,
        method: String,
        query: [String: String],
        json: [String: Any]?
    ) async throws -> (Data, URLResponse) {
        var components = URLComponents(url: resolve(path), resolvingAgainstBaseURL: false)
        if !query.isEmpty {
            components?.queryItems = query
                .filter { !$0.value.isEmpty }
                .map { URLQueryItem(name: $0.key, value: $0.value) }
        }
        guard let url = components?.url else {
            throw APIClientError.transport("地址无效")
        }
        var request = URLRequest(url: url)
        request.httpMethod = method
        request.setValue("application/json", forHTTPHeaderField: "Accept")
        applyOrigin(&request)
        if let json {
            request.setValue("application/json", forHTTPHeaderField: "Content-Type")
            request.httpBody = try JSONSerialization.data(withJSONObject: sanitize(json), options: [])
        }
        do {
            return try await session.data(for: request)
        } catch {
            throw APIClientError.transport(error.localizedDescription)
        }
    }

    private func resolve(_ path: String) -> URL {
        if let url = URL(string: path), url.scheme != nil { return url }
        return URL(string: path, relativeTo: baseURL)?.absoluteURL ?? baseURL
    }

    private func applyOrigin(_ request: inout URLRequest) {
        // Better Auth 的会话接口按 trusted origin 校验。原生请求没有浏览器 Origin，这里带上 API 自己的源。
        if let scheme = baseURL.scheme, let host = baseURL.host {
            let port = baseURL.port.map { ":\($0)" } ?? ""
            request.setValue("\(scheme)://\(host)\(port)", forHTTPHeaderField: "Origin")
        }
    }

    private func throwIfNeeded(response: URLResponse, data: Data, decodeJSON: Bool = true) throws {
        guard let http = response as? HTTPURLResponse else {
            throw APIClientError.transport("没有收到服务器响应")
        }
        if (200..<300).contains(http.statusCode) { return }
        var message = "请求失败 (\(http.statusCode))"
        if decodeJSON, let body = try? decoder.decode(APIErrorBody.self, from: data) {
            message = body.message ?? body.error ?? message
        }
        // 登录失败也是 401，但要把服务端的具体原因留给登录页。只有没有正文时才当成未登录。
        if http.statusCode == 401 && message == "请求失败 (401)" {
            throw APIClientError.unauthorized
        }
        throw APIClientError.server(message, http.statusCode)
    }

    private func sanitize(_ value: Any) -> Any {
        if value is NSNull { return NSNull() }
        if let dict = value as? [String: Any] {
            var next: [String: Any] = [:]
            for (key, item) in dict {
                next[key] = sanitize(item)
            }
            return next
        }
        if let array = value as? [Any] {
            return array.map(sanitize)
        }
        let mirror = Mirror(reflecting: value)
        if mirror.displayStyle == .optional {
            if let child = mirror.children.first {
                return sanitize(child.value)
            }
            return NSNull()
        }
        return value
    }
}

enum ServerConfig {
    static let production = URL(string: "https://gtd.livs.top")!
    private static let defaultsKey = "gtd.baseURL"

    static func resolvedURL() -> URL {
        let args = ProcessInfo.processInfo.arguments
        if let index = args.firstIndex(of: "-GTDBaseURL"), args.indices.contains(index + 1),
           let url = URL(string: args[index + 1]) {
            return url
        }
        if let stored = UserDefaults.standard.string(forKey: defaultsKey), let url = URL(string: stored) {
            return url
        }
        return production
    }

    static func persist(_ url: URL) {
        UserDefaults.standard.set(url.absoluteString, forKey: defaultsKey)
    }
}
