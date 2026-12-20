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
        webView.load(URLRequest(url: startURL))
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

        func webView(_ webView: WKWebView, didFinish navigation: WKNavigation!) {
            guard let url = webView.url, !finished else { return }
            if url.path == "/today" || url.path.hasPrefix("/today/") {
                finished = true
                webView.configuration.websiteDataStore.httpCookieStore.getAllCookies { cookies in
                    let relevant = cookies.filter { cookie in
                        cookie.domain == self.apiHost
                            || cookie.domain == ".\(self.apiHost)"
                            || self.apiHost.hasSuffix(cookie.domain.trimmingCharacters(in: CharacterSet(charactersIn: ".")))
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
