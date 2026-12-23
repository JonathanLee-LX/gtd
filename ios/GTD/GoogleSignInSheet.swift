import SwiftUI
import WebKit

struct GoogleSignInSheet: View {
    @Environment(AppModel.self) private var model
    @Environment(\.dismiss) private var dismiss
    var onFinished: () -> Void
    var onFailed: (String) -> Void

    @State private var startURL: URL?
    @State private var loadError: String?

    var body: some View {
        NavigationStack {
            Group {
                if let startURL {
                    GoogleAuthWebView(startURL: startURL, apiHost: model.baseURL.host ?? "") { result in
                        switch result {
                        case .success(let cookies):
                            Task {
                                do {
                                    try await model.finishGoogleSignIn(cookies: cookies)
                                    onFinished()
                                    dismiss()
                                } catch {
                                    onFailed(error.localizedDescription)
                                    dismiss()
                                }
                            }
                        case .failure(let message):
                            onFailed(message)
                            dismiss()
                        case .cancelled:
                            dismiss()
                        }
                    }
                } else if let loadError {
                    ContentUnavailableView("无法开始 Google 登录", systemImage: "exclamationmark.triangle", description: Text(loadError))
                } else {
                    ProgressView("正在打开 Google…")
                }
            }
            .navigationTitle("Google 登录")
            .navigationBarTitleDisplayMode(.inline)
            .toolbar {
                ToolbarItem(placement: .cancellationAction) {
                    Button("取消") { dismiss() }
                }
            }
            .task {
                do {
                    startURL = try await model.api.googleAuthorizationURL()
                } catch {
                    loadError = error.localizedDescription
                }
            }
        }
    }
}

private enum GoogleAuthResult {
    case success([HTTPCookie])
    case failure(String)
    case cancelled
}

private struct GoogleAuthWebView: UIViewRepresentable {
    let startURL: URL
    let apiHost: String
    var onResult: (GoogleAuthResult) -> Void

    func makeCoordinator() -> Coordinator {
        Coordinator(apiHost: apiHost, onResult: onResult)
    }

    func makeUIView(context: Context) -> WKWebView {
        let webView = WKWebView(frame: .zero)
        webView.navigationDelegate = context.coordinator
        // sign-in/social 的 state cookie 在 URLSession 的 cookie 罐里。
        // 回调发生在 WKWebView，必须先把这份 cookie 拷进去，否则 Better Auth 会判定 state 不匹配。
        context.coordinator.loadAfterCopyingAPICookies(webView, startURL: startURL)
        return webView
    }

    func updateUIView(_ uiView: WKWebView, context: Context) {}

    final class Coordinator: NSObject, WKNavigationDelegate {
        let apiHost: String
        let onResult: (GoogleAuthResult) -> Void
        private var finished = false

        init(apiHost: String, onResult: @escaping (GoogleAuthResult) -> Void) {
            self.apiHost = apiHost
            self.onResult = onResult
        }

        func loadAfterCopyingAPICookies(_ webView: WKWebView, startURL: URL) {
            let cookies = (HTTPCookieStorage.shared.cookies ?? []).filter { cookie in
                Self.matches(cookie, host: apiHost)
            }
            let store = webView.configuration.websiteDataStore.httpCookieStore
            Task { @MainActor in
                for cookie in cookies {
                    await withCheckedContinuation { (continuation: CheckedContinuation<Void, Never>) in
                        store.setCookie(cookie) { continuation.resume() }
                    }
                }
                webView.load(URLRequest(url: startURL))
            }
        }

        private static func matches(_ cookie: HTTPCookie, host: String) -> Bool {
            let domain = cookie.domain.trimmingCharacters(in: CharacterSet(charactersIn: "."))
            return cookie.domain == host
                || cookie.domain == ".\(host)"
                || host.hasSuffix(domain)
        }

        func webView(_ webView: WKWebView, didFinish navigation: WKNavigation!) {
            guard let url = webView.url, !finished else { return }
            if url.path == "/today" || url.path.hasPrefix("/today/") {
                finished = true
                webView.configuration.websiteDataStore.httpCookieStore.getAllCookies { cookies in
                    let relevant = cookies.filter { cookie in
                        Self.matches(cookie, host: self.apiHost)
                    }
                    self.onResult(.success(relevant))
                }
                return
            }
            if url.path == "/login", url.query?.contains("error=") == true {
                finished = true
                onResult(.failure("Google 登录没有完成。请确认这个 Google 账号已经有工作台账号。"))
            }
        }

        func webView(_ webView: WKWebView, didFail navigation: WKNavigation!, withError error: Error) {
            guard !finished else { return }
            finished = true
            onResult(.failure(error.localizedDescription))
        }

        func webView(_ webView: WKWebView, didFailProvisionalNavigation navigation: WKNavigation!, withError error: Error) {
            guard !finished else { return }
            let nsError = error as NSError
            if nsError.domain == NSURLErrorDomain && nsError.code == NSURLErrorCancelled { return }
            finished = true
            onResult(.failure(error.localizedDescription))
        }
    }
}
