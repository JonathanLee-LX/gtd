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
            Form {
                Section {
                    if mode == .signUp {
                        TextField("名字", text: $name)
                            .textContentType(.name)
                    }
                    TextField("邮箱", text: $email)
                        .textContentType(.username)
                        .keyboardType(.emailAddress)
                        .textInputAutocapitalization(.never)
                        .autocorrectionDisabled()
                    SecureField("密码", text: $password)
                        .textContentType(mode == .signIn ? .password : .newPassword)
                } header: {
                    Text(mode == .signIn ? "登录" : "注册")
                } footer: {
                    Text("和网页用同一套账号。登录状态保存在这台设备上。")
                }

                if let error {
                    Section {
                        Text(error).foregroundStyle(.red)
                    }
                }

                Section {
                    Button(mode == .signIn ? "登录" : "注册") {
                        Task { await submit() }
                    }
                    .buttonStyle(.borderedProminent)
                    .disabled(busy || email.isEmpty || password.count < 8 || (mode == .signUp && name.trimmingCharacters(in: .whitespaces).isEmpty))

                    if model.signupEnabled {
                        Button(mode == .signIn ? "没有账号？注册" : "已有账号？登录") {
                            mode = mode == .signIn ? .signUp : .signIn
                            error = nil
                        }
                    }

                    if mode == .signIn && model.googleEnabled {
                        Button("用 Google 登录") { showGoogle = true }
                    }
                }

                Section {
                    Button(showServer ? "收起服务器" : "服务器") {
                        showServer.toggle()
                    }
                    if showServer {
                        TextField("https://gtd.livs.top", text: $server)
                            .textInputAutocapitalization(.never)
                            .autocorrectionDisabled()
                            .keyboardType(.URL)
                        Button("使用这个地址") {
                            Task { await model.updateBaseURL(server) }
                        }
                    }
                } footer: {
                    Text("当前连接 \(model.baseURL.absoluteString)。通行密钥仍在网页上绑定和使用。")
                }
            }
            .navigationTitle("GTD")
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

    private func submit() async {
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
