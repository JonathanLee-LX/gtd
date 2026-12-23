import Foundation
import Observation

@MainActor
@Observable
final class AppModel {
    enum Phase: Equatable {
        case checking
        case signedOut
        case signedIn
        case unreachable(String)
    }

    var phase: Phase = .checking
    var me: MeResponse?
    var projects: [Project] = []
    var tags: [Tag] = []
    var signupEnabled = false
    var googleEnabled = false
    var alertMessage: String?
    var baseURL: URL

    let api: APIClient

    init(baseURL: URL = ServerConfig.resolvedURL()) {
        self.baseURL = baseURL
        self.api = APIClient(baseURL: baseURL)
    }

    var activeProjects: [Project] {
        projects.filter { !$0.isInbox && $0.archivedAt == nil }
    }

    var inboxProject: Project? {
        projects.first(where: \.isInbox)
    }

    func bootstrap() async {
        phase = .checking
        await api.setBaseURL(baseURL)
        do {
            let health = try await api.health()
            signupEnabled = health.signupEnabled
            googleEnabled = health.googleEnabled ?? false
        } catch {
            // 健康检查失败不挡会话恢复；真正的网络错误会在 me() 里出现。
        }
        await restoreSession()
    }

    func restoreSession() async {
        do {
            let profile = try await api.me()
            me = profile
            phase = .signedIn
            await refreshShell()
        } catch let error as APIClientError where error.isUnauthorized {
            me = nil
            phase = .signedOut
        } catch {
            phase = .unreachable(error.localizedDescription)
        }
    }

    func refreshShell() async {
        do {
            async let projectList = api.projects()
            async let tagList = api.tags()
            projects = try await projectList
            tags = try await tagList
        } catch {
            handle(error)
        }
    }

    func signIn(email: String, password: String) async throws {
        try await api.signIn(email: email, password: password)
        let profile = try await api.me()
        me = profile
        phase = .signedIn
        await refreshShell()
    }

    func signUp(name: String, email: String, password: String) async throws {
        try await api.signUp(name: name, email: email, password: password)
        let profile = try await api.me()
        me = profile
        phase = .signedIn
        await refreshShell()
    }

    func finishGoogleSignIn(cookies: [HTTPCookie]) async throws {
        await api.adoptCookies(cookies)
        let profile = try await api.me()
        me = profile
        phase = .signedIn
        await refreshShell()
    }

    func signOut() async {
        try? await api.signOut()
        await api.clearCookies()
        me = nil
        projects = []
        tags = []
        phase = .signedOut
    }

    func updateBaseURL(_ raw: String) async {
        let trimmed = raw.trimmingCharacters(in: .whitespacesAndNewlines).trimmingCharacters(in: CharacterSet(charactersIn: "/"))
        guard let url = URL(string: trimmed), url.scheme == "https" || url.scheme == "http" else {
            alertMessage = "服务器地址无效"
            return
        }
        baseURL = url
        ServerConfig.persist(url)
        await api.setBaseURL(url)
        await bootstrap()
    }

    func handle(_ error: Error) {
        if let apiError = error as? APIClientError, apiError.isUnauthorized {
            me = nil
            phase = .signedOut
            return
        }
        alertMessage = error.localizedDescription
    }
}
