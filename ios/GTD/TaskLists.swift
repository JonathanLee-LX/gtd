import SwiftUI
import UIKit

struct FocusListView: View {
    @Environment(AppModel.self) private var model
    @State private var today = Labels.todayYMD()
    @State private var tasks: [TaskItem] = []
    @State private var loading = true
    @State private var error: String?
    @State private var showAI = false

    var body: some View {
        TaskBoardView(
            title: "今日焦点",
            hint: "\(today) · 逾期、今天到期、下一步和 P1",
            placeholder: "直接记下今天要推进的事",
            emptyText: "今天还没有焦点任务。先去收件箱清一轮，或在这里新建。",
            tasks: tasks,
            loading: loading,
            error: error,
            inboxProcess: false,
            onReload: { await load() },
            onCreate: { title in
                _ = try await model.api.createTask(["title": title, "status": "next"])
                await load()
            },
            onComplete: complete,
            onDelete: delete
        )
        .toolbar {
            ToolbarItem(placement: .topBarTrailing) {
                Button("智能记下", systemImage: "sparkles") { showAI = true }
            }
        }
        .sheet(isPresented: $showAI) {
            AICaptureSheet {
                await load()
            }
        }
        .task { await load() }
    }

    private func load() async {
        loading = tasks.isEmpty
        error = nil
        do {
            let page = try await model.api.focus()
            today = page.today
            tasks = page.items
        } catch {
            self.error = error.localizedDescription
            model.handle(error)
        }
        loading = false
    }

    private func complete(_ task: TaskItem) async {
        do {
            _ = try await model.api.completeTask(id: task.id)
            UIImpactFeedbackGenerator(style: .medium).impactOccurred()
            tasks.removeAll { $0.id == task.id }
        } catch {
            model.handle(error)
        }
    }

    private func delete(_ task: TaskItem) async {
        do {
            try await model.api.deleteTask(id: task.id)
            tasks.removeAll { $0.id == task.id }
        } catch {
            model.handle(error)
        }
    }
}

struct StatusListView: View {
    @Environment(AppModel.self) private var model
    let status: TaskStatus
    @State private var tasks: [TaskItem] = []
    @State private var loading = true
    @State private var error: String?

    var body: some View {
        TaskBoardView(
            title: status == .inbox ? "收件箱" : status.label,
            hint: hint,
            placeholder: placeholder,
            emptyText: emptyText,
            tasks: tasks,
            loading: loading,
            error: error,
            inboxProcess: status == .inbox,
            onReload: { await load() },
            onCreate: { title in
                var body: [String: Any] = ["title": title, "status": status.rawValue]
                if status == .inbox, let inbox = model.inboxProject {
                    body["projectId"] = inbox.id
                }
                _ = try await model.api.createTask(body)
                await load()
            },
            onComplete: complete,
            onDelete: delete,
            onProcessed: { await load() }
        )
        .task { await load() }
    }

    private var hint: String {
        switch status {
        case .inbox: "先捕获，再整理成下一步 / 等待 / 将来，或丢掉。"
        case .next: "可立刻动手的下一步行动。"
        case .waiting: "交给别人或外部结果的事项。"
        case .scheduled: "已定日期、尚未按今日焦点处理的安排。"
        case .someday: "以后也许要做，现在先不推进。"
        default: ""
        }
    }

    private var placeholder: String {
        status == .inbox ? "随便记一条，进入收件箱" : "记下一条\(status.label)"
    }

    private var emptyText: String {
        switch status {
        case .inbox: "收件箱是空的。这是一件好事。"
        case .next: "还没有下一步。从收件箱整理几条过来。"
        case .waiting: "没有等待中的任务。"
        case .scheduled: "还没有已安排的任务。"
        case .someday: "将来列表是空的。"
        default: "没有任务。"
        }
    }

    private func load() async {
        loading = tasks.isEmpty
        error = nil
        do {
            tasks = try await model.api.tasks(query: ["status": status.rawValue])
        } catch {
            self.error = error.localizedDescription
            model.handle(error)
        }
        loading = false
    }

    private func complete(_ task: TaskItem) async {
        do {
            _ = try await model.api.completeTask(id: task.id)
            UIImpactFeedbackGenerator(style: .medium).impactOccurred()
            tasks.removeAll { $0.id == task.id }
        } catch {
            model.handle(error)
        }
    }

    private func delete(_ task: TaskItem) async {
        do {
            try await model.api.deleteTask(id: task.id)
            tasks.removeAll { $0.id == task.id }
        } catch {
            model.handle(error)
        }
    }
}

struct ProjectTasksView: View {
    @Environment(AppModel.self) private var model
    let project: Project
    @State private var tasks: [TaskItem] = []
    @State private var loading = true
    @State private var error: String?

    var body: some View {
        TaskBoardView(
            title: project.name,
            hint: "这个项目里还没完成的任务。",
            placeholder: "给这个项目记一条",
            emptyText: "这个项目还没有任务。",
            tasks: tasks,
            loading: loading,
            error: error,
            inboxProcess: false,
            onReload: { await load() },
            onCreate: { title in
                _ = try await model.api.createTask([
                    "title": title,
                    "projectId": project.id,
                    "status": "next",
                ])
                await load()
            },
            onComplete: { task in
                do {
                    _ = try await model.api.completeTask(id: task.id)
                    UIImpactFeedbackGenerator(style: .medium).impactOccurred()
                    tasks.removeAll { $0.id == task.id }
                } catch {
                    model.handle(error)
                }
            },
            onDelete: { task in
                do {
                    try await model.api.deleteTask(id: task.id)
                    tasks.removeAll { $0.id == task.id }
                } catch {
                    model.handle(error)
                }
            }
        )
        .toolbar {
            ToolbarItem(placement: .topBarTrailing) {
                Button("归档") {
                    Task {
                        do {
                            _ = try await model.api.updateProject(id: project.id, body: ["archived": true])
                            await model.refreshShell()
                        } catch {
                            model.handle(error)
                        }
                    }
                }
            }
        }
        .task { await load() }
    }

    private func load() async {
        loading = tasks.isEmpty
        do {
            tasks = try await model.api.tasks(query: ["projectId": project.id])
        } catch {
            self.error = error.localizedDescription
            model.handle(error)
        }
        loading = false
    }
}

struct TaskBoardView: View {
    @Environment(AppModel.self) private var model
    let title: String
    let hint: String
    let placeholder: String
    let emptyText: String
    let tasks: [TaskItem]
    let loading: Bool
    let error: String?
    let inboxProcess: Bool
    let onReload: () async -> Void
    let onCreate: (String) async throws -> Void
    let onComplete: (TaskItem) async -> Void
    let onDelete: (TaskItem) async -> Void
    var onProcessed: (() async -> Void)? = nil

    @State private var draft = ""
    @State private var creating = false
    @State private var pendingDelete: TaskItem?
    @State private var waitingTask: TaskItem?
    @State private var waitingOn = ""

    var body: some View {
        List {
            Section {
                Text(hint)
                    .font(.subheadline)
                    .foregroundStyle(.secondary)
                    .listRowBackground(Color.clear)
                HStack {
                    TextField(placeholder, text: $draft)
                        .textInputAutocapitalization(.sentences)
                        .submitLabel(.done)
                        .onSubmit { Task { await create() } }
                    Button {
                        Task { await create() }
                    } label: {
                        Image(systemName: "plus.circle.fill")
                    }
                    .disabled(creating || draft.trimmingCharacters(in: .whitespacesAndNewlines).isEmpty)
                    .accessibilityLabel("创建")
                }
            }

            if loading && tasks.isEmpty {
                Section { ProgressView("加载中…") }
            } else if let error, tasks.isEmpty {
                Section {
                    Text(error).foregroundStyle(.red)
                    Button("重试") { Task { await onReload() } }
                }
            } else if tasks.isEmpty {
                Section {
                    Text(emptyText).foregroundStyle(.secondary)
                }
            } else {
                Section {
                    ForEach(tasks) { task in
                        VStack(alignment: .leading, spacing: 8) {
                            HStack(alignment: .top, spacing: 10) {
                                Button {
                                    Task { await onComplete(task) }
                                } label: {
                                    Image(systemName: "circle")
                                        .font(.title3)
                                }
                                .buttonStyle(.plain)
                                .accessibilityLabel("完成 \(task.title)")
                                NavigationLink {
                                    TaskDetailView(taskID: task.id)
                                } label: {
                                    TaskRowView(task: task)
                                }
                            }
                            if inboxProcess {
                                InboxProcessBar(disabled: false) { action in
                                    if action == .waiting {
                                        waitingTask = task
                                        waitingOn = task.waitingOn ?? ""
                                    } else {
                                        Task { await process(task, action: action, waitingOn: nil) }
                                    }
                                }
                            }
                        }
                        .swipeActions(edge: .leading) {
                            Button("完成") { Task { await onComplete(task) } }
                                .tint(.green)
                        }
                        .swipeActions(edge: .trailing) {
                            Button("删除", role: .destructive) { pendingDelete = task }
                        }
                    }
                }
            }
        }
        .navigationTitle(title)
        .dismissesKeyboard()
        .refreshable { await onReload() }
        .confirmationDialog("删除这条任务？", isPresented: Binding(
            get: { pendingDelete != nil },
            set: { if !$0 { pendingDelete = nil } }
        ), titleVisibility: .visible) {
            Button("删除", role: .destructive) {
                if let pendingDelete {
                    Task { await onDelete(pendingDelete) }
                }
                pendingDelete = nil
            }
        }
        .alert("在等谁？", isPresented: Binding(
            get: { waitingTask != nil },
            set: { if !$0 { waitingTask = nil } }
        )) {
            TextField("对方或事项", text: $waitingOn)
            Button("取消", role: .cancel) { waitingTask = nil }
            Button("等待") {
                if let waitingTask {
                    let who = waitingOn.trimmingCharacters(in: .whitespacesAndNewlines)
                    Task { await process(waitingTask, action: .waiting, waitingOn: who) }
                }
                waitingTask = nil
            }
        }
    }

    private func create() async {
        let title = draft.trimmingCharacters(in: .whitespacesAndNewlines)
        guard !title.isEmpty, !creating else { return }
        creating = true
        defer { creating = false }
        do {
            try await onCreate(title)
            draft = ""
        } catch {
            model.handle(error)
        }
    }

    private func process(_ task: TaskItem, action: InboxAction, waitingOn: String?) async {
        if action == .waiting && (waitingOn ?? "").isEmpty {
            model.alertMessage = "请填写在等谁"
            return
        }
        do {
            _ = try await model.api.processInbox(id: task.id, action: action, waitingOn: waitingOn)
            await onProcessed?()
        } catch {
            model.handle(error)
        }
    }
}

struct TaskRowView: View {
    let task: TaskItem

    var body: some View {
        VStack(alignment: .leading, spacing: 4) {
            Text(task.title)
                .font(.body)
                .foregroundStyle(.primary)
            HStack(spacing: 6) {
                Text(Labels.status(task.status))
                Text(task.projectName)
                if task.priority != "none" {
                    Text(Labels.priority(task.priority))
                }
                let due = Labels.due(task.dueAt)
                if !due.isEmpty {
                    Text(due).foregroundStyle(due.hasPrefix("逾期") ? .red : .secondary)
                }
                if let waiting = task.waitingOn, !waiting.isEmpty {
                    Text("等 \(waiting)")
                }
            }
            .font(.caption)
            .foregroundStyle(.secondary)
            if !task.tags.isEmpty {
                Text(task.tags.map(\.name).joined(separator: " "))
                    .font(.caption2)
                    .foregroundStyle(.secondary)
            }
        }
        .padding(.vertical, 2)
    }
}

struct InboxProcessBar: View {
    var disabled: Bool
    var onProcess: (InboxAction) -> Void

    var body: some View {
        HStack {
            Button("下一步") { onProcess(.next) }
            Button("等待") { onProcess(.waiting) }
            Button("将来") { onProcess(.someday) }
            Button("丢掉", role: .destructive) { onProcess(.discard) }
        }
        .buttonStyle(.bordered)
        .controlSize(.small)
        .disabled(disabled)
    }
}
