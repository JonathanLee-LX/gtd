import SwiftUI

struct LoginView: View {
    @Environment(AppModel.self) private var model
    @State private var mode: Mode = .signIn
    @State private var name = ""
    @State private var email = ""
    @State private var password = ""
    @State private var server = ""
    @State private var busy = false
    @State private var error: String?
    @State private var showServer = false
    @State private var showGoogle = false

    private enum Mode { case signIn, signUp }

    var body: some View {
        NavigationStack {
            ScrollView {
                VStack(alignment: .leading, spacing: 20) {
                    Text(mode == .signIn ? "登录" : "注册")
                        .font(.largeTitle.bold())

                    VStack(spacing: 12) {
                        if mode == .signUp {
                            TextField("名字", text: $name)
                                .textContentType(.name)
                                .loginField()
                        }
                        TextField("邮箱", text: $email)
                            .textContentType(.username)
                            .keyboardType(.emailAddress)
                            .textInputAutocapitalization(.never)
                            .autocorrectionDisabled()
                            .loginField()
                        SecureField("密码", text: $password)
                            .textContentType(mode == .signIn ? .password : .newPassword)
                            .loginField()
                            .onSubmit { Task { await submit() } }
                    }

                    if let error {
                        Text(error)
                            .font(.footnote)
                            .foregroundStyle(.red)
                    }

                    Button {
                        Task { await submit() }
                    } label: {
                        Text(mode == .signIn ? "登录" : "注册")
                            .frame(maxWidth: .infinity)
                    }
                    .buttonStyle(.borderedProminent)
                    .controlSize(.large)
                    .disabled(!canSubmit)

                    if mode == .signIn && model.googleEnabled {
                        Button("用 Google 登录") { showGoogle = true }
                            .buttonStyle(.bordered)
                            .controlSize(.large)
                            .frame(maxWidth: .infinity)
                            .disabled(busy)
                    }

                    if model.signupEnabled {
                        Button(mode == .signIn ? "注册" : "返回登录") {
                            mode = mode == .signIn ? .signUp : .signIn
                            error = nil
                        }
                        .font(.subheadline)
                    }

                    Spacer(minLength: 12)

                    Button(showServer ? "收起服务器" : "服务器") {
                        showServer.toggle()
                    }
                    .font(.footnote)
                    .foregroundStyle(.secondary)

                    if showServer {
                        TextField("https://gtd.livs.top", text: $server)
                            .textInputAutocapitalization(.never)
                            .autocorrectionDisabled()
                            .keyboardType(.URL)
                            .loginField()
                        Button("使用这个地址") {
                            Task { await model.updateBaseURL(server) }
                        }
                        .font(.subheadline)
                    }
                }
                .padding(24)
                .frame(maxWidth: 420, alignment: .leading)
            }
            .scrollDismissesKeyboard(.interactively)
            .disabled(busy)
            .overlay {
                if busy { ProgressView() }
            }
            .onAppear { server = model.baseURL.absoluteString }
            .sheet(isPresented: $showGoogle) {
                GoogleSignInSheet(
                    onFinished: {},
                    onFailed: { message in error = message }
                )
            }
        }
    }

    private var canSubmit: Bool {
        !busy
            && !email.isEmpty
            && password.count >= 8
            && (mode == .signIn || !name.trimmingCharacters(in: .whitespaces).isEmpty)
    }

    private func submit() async {
        guard canSubmit else { return }
        busy = true
        error = nil
        defer { busy = false }
        do {
            if mode == .signIn {
                try await model.signIn(email: email.trimmingCharacters(in: .whitespaces), password: password)
            } else {
                try await model.signUp(
                    name: name.trimmingCharacters(in: .whitespaces),
                    email: email.trimmingCharacters(in: .whitespaces),
                    password: password
                )
            }
        } catch {
            self.error = error.localizedDescription
        }
    }
}

private extension View {
    func loginField() -> some View {
        textFieldStyle(.roundedBorder)
            .controlSize(.large)
    }
}
