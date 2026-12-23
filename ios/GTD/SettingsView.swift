import SwiftUI
import UIKit

struct SettingsView: View {
    @Environment(AppModel.self) private var model
    @State private var settings: NotificationSettings?
    @State private var tokens: [APIToken] = []
    @State private var deleted: [TaskItem] = []
    @State private var tokenName = ""
    @State private var createdToken: CreatedToken?
    @State private var loading = true

    private let times = stride(from: 0, through: 23 * 60 + 45, by: 15).map { minutes -> String in
        String(format: "%02d:%02d", minutes / 60, minutes % 60)
    }

    var body: some View {
        Form {
            if let user = model.me?.user {
                Section("账号") {
                    LabeledContent("名字", value: user.name)
                    LabeledContent("邮箱", value: user.email)
                    LabeledContent("服务器", value: model.baseURL.host ?? model.baseURL.absoluteString)
                    Text("通行密钥请在网页设置里管理。iOS 应用用同一邮箱密码登录。")
                        .font(.footnote)
                        .foregroundStyle(.secondary)
                }
            }

            if settings != nil {
                Section("到期提醒") {
                    Toggle("开启每日汇总", isOn: binding(\.enabled))
                    Picker("汇总时间", selection: binding(\.digestTime)) {
                        ForEach(times, id: \.self) { Text($0).tag($0) }
                    }
                    Toggle("包含逾期", isOn: binding(\.includeOverdue))
                    Toggle("明天到期预览", isOn: binding(\.tomorrowEnabled))
                    if settings?.tomorrowEnabled == true {
                        Picker("预览时间", selection: binding(\.tomorrowTime)) {
                            ForEach(times, id: \.self) { Text($0).tag($0) }
                        }
                    }
                    TextField("时区", text: binding(\.timeZone))
                        .textInputAutocapitalization(.never)
                        .autocorrectionDisabled()
                        .submitLabel(.done)
                    Text("推送目前走网页通知。这里改的是同一份提醒时间和时区；已订阅的设备会继续收到。")
                        .font(.footnote)
                        .foregroundStyle(.secondary)
                    Button("保存提醒设置") {
                        Task { await saveNotifications() }
                    }
                }
            }

            Section("API Token") {
                Text("给 MCP 助手用。明文只显示一次。用 Token 创建的任务来源是助手，不是人。")
                    .font(.footnote)
                    .foregroundStyle(.secondary)
                ForEach(tokens) { token in
                    VStack(alignment: .leading) {
                        Text(token.name)
                        Text("\(token.prefix)…\(token.revokedAt == nil ? "" : " · 已撤销")")
                            .font(.caption)
                            .foregroundStyle(.secondary)
                    }
                    .swipeActions {
                        if token.revokedAt == nil {
                            Button("撤销", role: .destructive) {
                                Task { await revoke(token) }
                            }
                        }
                    }
                }
                HStack {
                    TextField("Token 名称", text: $tokenName)
                        .submitLabel(.done)
                        .onSubmit { Task { await createToken() } }
                    Button("创建") { Task { await createToken() } }
                        .disabled(tokenName.trimmingCharacters(in: .whitespaces).isEmpty)
                }
                if let createdToken {
                    Text(createdToken.token)
                        .font(.footnote.monospaced())
                        .textSelection(.enabled)
                    Button("复制") {
                        UIPasteboard.general.string = createdToken.token
                    }
                }
            }

            Section("已归档项目") {
                let archived = model.projects.filter { $0.archivedAt != nil }
                if archived.isEmpty {
                    Text("没有已归档项目。").foregroundStyle(.secondary)
                }
                ForEach(archived) { project in
                    HStack {
                        Text(project.name)
                        Spacer()
                        Button("恢复") {
                            Task { await unarchive(project) }
                        }
                    }
                }
            }

            Section("回收站") {
                Text("删除的任务保留 30 天。")
                    .font(.footnote)
                    .foregroundStyle(.secondary)
                if deleted.isEmpty {
                    Text("回收站是空的。").foregroundStyle(.secondary)
                }
                ForEach(deleted) { task in
                    HStack {
                        VStack(alignment: .leading) {
                            Text(task.title)
                            Text(task.deletedAt?.prefix(10) ?? "")
                                .font(.caption)
                                .foregroundStyle(.secondary)
                        }
                        Spacer()
                        Button("恢复") {
                            Task { await restore(task) }
                        }
                    }
                }
            }

            Section {
                Button("退出登录", role: .destructive) {
                    Task { await model.signOut() }
                }
            }
        }
        .navigationTitle("设置")
        .dismissesKeyboard()
        .overlay {
            if loading { ProgressView() }
        }
        .task { await load() }
        .refreshable { await load() }
    }

    private func binding<T>(_ keyPath: WritableKeyPath<NotificationSettings, T>) -> Binding<T> {
        Binding(
            get: { settings![keyPath: keyPath] },
            set: { settings![keyPath: keyPath] = $0 }
        )
    }

    private func load() async {
        loading = true
        defer { loading = false }
        do {
            async let note = model.api.notificationSettings()
            async let tokenList = model.api.tokens()
            async let trash = model.api.deletedTasks()
            settings = try await note
            tokens = try await tokenList
            deleted = try await trash
            await model.refreshShell()
        } catch {
            model.handle(error)
        }
    }

    private func saveNotifications() async {
        guard let settings else { return }
        do {
            self.settings = try await model.api.saveNotificationSettings(settings)
        } catch {
            model.handle(error)
        }
    }

    private func createToken() async {
        let name = tokenName.trimmingCharacters(in: .whitespacesAndNewlines)
        guard !name.isEmpty else { return }
        do {
            createdToken = try await model.api.createToken(name: name)
            tokenName = ""
            tokens = try await model.api.tokens()
        } catch {
            model.handle(error)
        }
    }

    private func revoke(_ token: APIToken) async {
        do {
            try await model.api.revokeToken(id: token.id)
            tokens = try await model.api.tokens()
        } catch {
            model.handle(error)
        }
    }

    private func unarchive(_ project: Project) async {
        do {
            _ = try await model.api.updateProject(id: project.id, body: ["archived": false])
            await model.refreshShell()
        } catch {
            model.handle(error)
        }
    }

    private func restore(_ task: TaskItem) async {
        do {
            _ = try await model.api.restoreTask(id: task.id)
            deleted = try await model.api.deletedTasks()
        } catch {
            model.handle(error)
        }
    }
}
