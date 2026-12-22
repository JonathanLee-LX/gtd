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
    @State private var emailLoginOpen = false
    @FocusState private var focus: Field?

    private enum Mode: Hashable { case signIn, signUp }
    private enum Field { case name, email, password, server }

    var body: some View {
        NavigationStack {
            ScrollView {
                VStack(spacing: 22) {
                    header
                    if model.signupEnabled {
                        Picker("方式", selection: $mode) {
                            Text("登录").tag(Mode.signIn)
                            Text("注册").tag(Mode.signUp)
                        }
                        .pickerStyle(.segmented)
                        .onChange(of: mode) { _, _ in
                            error = nil
                            emailLoginOpen = false
                        }
                    }
                    if mode == .signIn {
                        googleButton
                    }
                    if let error {
                        Text(error)
                            .font(.footnote)
                            .foregroundStyle(.red)
                            .frame(maxWidth: .infinity, alignment: .leading)
                    }
                    if mode == .signIn && !emailLoginOpen {
                        Button("使用邮箱登录") {
                            emailLoginOpen = true
                        }
                        .font(.subheadline)
                    }
                    if mode == .signUp || emailLoginOpen {
                        if mode == .signIn {
                            divider("或使用邮箱")
                        }
                        formCard
                        actions
                        if mode == .signIn {
                            Button("收起邮箱登录") {
                                focus = nil
                                Keyboard.dismiss()
                                emailLoginOpen = false
                            }
                            .font(.subheadline)
                        }
                    }
                    serverControls
                }
                .padding(.horizontal, 20)
                .padding(.top, 12)
                .padding(.bottom, 28)
                .frame(maxWidth: 440)
                .frame(maxWidth: .infinity)
            }
            .dismissesKeyboard()
            .background(Color(.systemGroupedBackground))
            .contentShape(Rectangle())
            .onTapGesture {
                focus = nil
                Keyboard.dismiss()
            }
            .navigationBarTitleDisplayMode(.inline)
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

    private var header: some View {
        VStack(spacing: 14) {
            ChecklistMark()
                .frame(width: 92, height: 92)
                .accessibilityHidden(true)
            Text("GTD")
                .font(.largeTitle.bold())
            Text(mode == .signIn ? "用 Google 登录，继续处理今天的事" : "注册后开始整理任务")
                .font(.subheadline)
                .foregroundStyle(.secondary)
            HStack(spacing: 8) {
                flowChip("今日", systemImage: "sun.max.fill")
                flowChip("收件箱", systemImage: "tray.fill")
                flowChip("下一步", systemImage: "checklist")
            }
        }
        .frame(maxWidth: .infinity)
        .padding(.top, 8)
    }

    private var formCard: some View {
        VStack(spacing: 0) {
            if mode == .signUp {
                fieldRow(icon: "person") {
                    TextField("名字", text: $name)
                        .textContentType(.name)
                        .focused($focus, equals: .name)
                        .submitLabel(.next)
                        .onSubmit { focus = .email }
                }
                Divider().padding(.leading, 46)
            }
            fieldRow(icon: "envelope") {
                TextField("邮箱", text: $email)
                    .textContentType(.username)
                    .keyboardType(.emailAddress)
                    .textInputAutocapitalization(.never)
                    .autocorrectionDisabled()
                    .focused($focus, equals: .email)
                    .submitLabel(.next)
                    .onSubmit { focus = .password }
            }
            Divider().padding(.leading, 46)
            fieldRow(icon: "lock") {
                SecureField("密码", text: $password)
                    .textContentType(mode == .signIn ? .password : .newPassword)
                    .focused($focus, equals: .password)
                    .submitLabel(.go)
                    .onSubmit { Task { await submit() } }
            }
        }
        .background(Color(.secondarySystemGroupedBackground), in: RoundedRectangle(cornerRadius: 14, style: .continuous))
    }

    private var googleButton: some View {
        Button {
            if model.googleEnabled {
                showGoogle = true
            } else {
                error = "这个服务器还没有配置 Google 登录。"
            }
        } label: {
            HStack(spacing: 8) {
                Image("GoogleG")
                    .resizable()
                    .scaledToFit()
                    .frame(width: 18, height: 18)
                    .accessibilityHidden(true)
                Text("用 Google 登录")
                    .font(.headline)
            }
            .frame(maxWidth: .infinity)
        }
        .buttonStyle(.borderedProminent)
        .controlSize(.large)
        .disabled(busy)
    }

    private var actions: some View {
        Button {
            Task { await submit() }
        } label: {
            Text(mode == .signIn ? "用邮箱登录" : "注册")
                .font(.headline)
                .frame(maxWidth: .infinity)
        }
        .modifier(EmailSubmitStyle(prominent: mode == .signUp))
        .controlSize(.large)
        .disabled(!canSubmit)
    }

    private func divider(_ title: String) -> some View {
        HStack(spacing: 10) {
            Rectangle().fill(Color(.separator)).frame(height: 1)
            Text(title)
                .font(.footnote)
                .foregroundStyle(.secondary)
            Rectangle().fill(Color(.separator)).frame(height: 1)
        }
    }

    private var serverControls: some View {
        VStack(spacing: 10) {
            Button(showServer ? "收起服务器" : "服务器") {
                showServer.toggle()
            }
            .font(.footnote)
            .foregroundStyle(.secondary)

            if showServer {
                fieldRow(icon: "network") {
                    TextField("https://gtd.livs.top", text: $server)
                        .textInputAutocapitalization(.never)
                        .autocorrectionDisabled()
                        .keyboardType(.URL)
                        .focused($focus, equals: .server)
                        .submitLabel(.go)
                        .onSubmit { Task { await model.updateBaseURL(server) } }
                }
                .background(Color(.secondarySystemGroupedBackground), in: RoundedRectangle(cornerRadius: 14, style: .continuous))

                Button("使用这个地址") {
                    Task { await model.updateBaseURL(server) }
                }
                .font(.subheadline)
            }
        }
        .padding(.top, 4)
    }

    private func fieldRow<Content: View>(icon: String, @ViewBuilder content: () -> Content) -> some View {
        HStack(spacing: 12) {
            Image(systemName: icon)
                .font(.body)
                .foregroundStyle(.secondary)
                .frame(width: 22)
            content()
        }
        .padding(.horizontal, 14)
        .padding(.vertical, 12)
    }

    private func flowChip(_ title: String, systemImage: String) -> some View {
        Label(title, systemImage: systemImage)
            .font(.caption.weight(.medium))
            .padding(.horizontal, 10)
            .padding(.vertical, 6)
            .background(Color(.secondarySystemGroupedBackground), in: Capsule())
            .foregroundStyle(.secondary)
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
        focus = nil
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

private struct EmailSubmitStyle: ViewModifier {
    let prominent: Bool

    func body(content: Content) -> some View {
        if prominent {
            content.buttonStyle(.borderedProminent)
        } else {
            content.buttonStyle(.bordered)
        }
    }
}

/// 和应用图标同一套清单：第一项已完成，后面两项还在排队。
private struct ChecklistMark: View {
    var body: some View {
        ZStack {
            RoundedRectangle(cornerRadius: 24, style: .continuous)
                .fill(Color(.secondarySystemGroupedBackground))
                .shadow(color: .black.opacity(0.06), radius: 10, y: 4)
            VStack(alignment: .leading, spacing: 9) {
                checklistRow(done: true, bar: Color.primary.opacity(0.82), width: 34)
                checklistRow(done: false, bar: Color.secondary.opacity(0.35), width: 38)
                checklistRow(done: false, bar: Color.secondary.opacity(0.28), width: 28)
            }
        }
    }

    private func checklistRow(done: Bool, bar: Color, width: CGFloat) -> some View {
        HStack(spacing: 8) {
            ZStack {
                Circle()
                    .fill(done ? Color.blue : Color.secondary.opacity(0.28))
                    .frame(width: 16, height: 16)
                if done {
                    Image(systemName: "checkmark")
                        .font(.system(size: 8, weight: .bold))
                        .foregroundStyle(.white)
                }
            }
            Capsule()
                .fill(bar)
                .frame(width: width, height: 8)
        }
    }
}
