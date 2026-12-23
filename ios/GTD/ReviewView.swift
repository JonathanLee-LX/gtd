import SwiftUI

struct ReviewView: View {
    @Environment(AppModel.self) private var model
    @State private var step: Step = .inbox
    @State private var inbox: [TaskItem] = []
    @State private var waiting: [TaskItem] = []
    @State private var someday: [TaskItem] = []
    @State private var nextByProject: [String: Int] = [:]
    @State private var projectChoice: [String: String] = [:]
    @State private var loading = true
    @State private var busy = false
    @State private var waitingTask: TaskItem?
    @State private var waitingOn = ""
    @State private var nextProject: Project?
    @State private var nextTitle = ""

    private enum Step: Int, CaseIterable {
        case inbox, waiting, someday, projects, done

        var label: String {
            switch self {
            case .inbox: "清收件箱"
            case .waiting: "检查等待"
            case .someday: "审视将来"
            case .projects: "项目下一步"
            case .done: "完成"
            }
        }
    }

    var body: some View {
        List {
            Section {
                Text("按顺序清零收件箱、检查等待与将来，并确认每个项目都有下一步。")
                    .foregroundStyle(.secondary)
                Picker("步骤", selection: $step) {
                    ForEach(Step.allCases.filter { $0 != .done }, id: \.self) { item in
                        Text(item.label).tag(item)
                    }
                }
                .pickerStyle(.segmented)
            }

            if loading {
                ProgressView("加载周回顾…")
            } else {
                switch step {
                case .inbox: inboxSection
                case .waiting: waitingSection
                case .someday: somedaySection
                case .projects: projectsSection
                case .done:
                    Text("这一轮回顾做完了。")
                }
            }

            Section {
                HStack {
                    Button("上一步") { move(-1) }
                        .disabled(step == .inbox)
                    Spacer()
                    Button(step == .projects ? "完成回顾" : "下一步") { move(1) }
                }
            }
        }
        .navigationTitle("周回顾")
        .dismissesKeyboard()
        .task { await load() }
        .refreshable { await load() }
        .alert("在等谁？", isPresented: Binding(
            get: { waitingTask != nil },
            set: { if !$0 { waitingTask = nil } }
        )) {
            TextField("对方或事项", text: $waitingOn)
            Button("取消", role: .cancel) { waitingTask = nil }
            Button("等待") {
                if let waitingTask {
                    Task { await process(waitingTask, .waiting, waitingOn: waitingOn) }
                }
                waitingTask = nil
            }
        }
        .alert("下一步", isPresented: Binding(
            get: { nextProject != nil },
            set: { if !$0 { nextProject = nil } }
        )) {
            TextField("行动", text: $nextTitle)
            Button("取消", role: .cancel) { nextProject = nil }
            Button("添加") {
                if let nextProject {
                    Task { await addNext(nextProject) }
                }
            }
        }
    }

    @ViewBuilder private var inboxSection: some View {
        Section("剩 \(inbox.count) 条") {
            if inbox.isEmpty {
                Text("收件箱已清空。")
            }
            ForEach(inbox) { task in
                VStack(alignment: .leading, spacing: 8) {
                    Text(task.title).font(.headline)
                    Picker("项目", selection: Binding(
                        get: { projectChoice[task.id] ?? task.projectId },
                        set: { projectChoice[task.id] = $0 }
                    )) {
                        ForEach(model.projects.filter { $0.archivedAt == nil }) { project in
                            Text(project.name).tag(project.id)
                        }
                    }
                    InboxProcessBar(disabled: busy) { action in
                        if action == .waiting {
                            waitingTask = task
                            waitingOn = ""
                        } else {
                            Task { await process(task, action, waitingOn: nil) }
                        }
                    }
                    Button("仅归项目") {
                        Task { await patch(task.id, ["projectId": projectChoice[task.id] ?? task.projectId]) }
                    }
                    .disabled(busy)
                }
            }
        }
    }

    @ViewBuilder private var waitingSection: some View {
        Section("共 \(waiting.count) 条") {
            if waiting.isEmpty { Text("没有等待中的任务。") }
            ForEach(waiting) { task in
                VStack(alignment: .leading, spacing: 8) {
                    Text(task.title).font(.headline)
                    Text(task.waitingOn.map { "等：\($0)" } ?? "未填写等待对象")
                        .font(.caption)
                        .foregroundStyle(.secondary)
                    HStack {
                        Button("要催") { Task { await nudge(task) } }
                        Button("改下一步") { Task { await patch(task.id, ["status": "next"]) } }
                        Button("取消", role: .destructive) { Task { await patch(task.id, ["status": "cancelled"]) } }
                    }
                    .buttonStyle(.bordered)
                    .controlSize(.small)
                    .disabled(busy)
                }
            }
        }
    }

    @ViewBuilder private var somedaySection: some View {
        Section("共 \(someday.count) 条") {
            if someday.isEmpty { Text("将来列表是空的。") }
            ForEach(someday) { task in
                VStack(alignment: .leading, spacing: 8) {
                    Text(task.title).font(.headline)
                    HStack {
                        Button("升成下一步") { Task { await patch(task.id, ["status": "next"]) } }
                        Button("丢掉", role: .destructive) { Task { await patch(task.id, ["status": "cancelled"]) } }
                    }
                    .buttonStyle(.bordered)
                    .controlSize(.small)
                    .disabled(busy)
                }
            }
        }
    }

    @ViewBuilder private var projectsSection: some View {
        let missing = model.activeProjects.filter { (nextByProject[$0.id] ?? 0) < 1 }
        Section("缺下一步 \(missing.count) 个") {
            if model.activeProjects.isEmpty {
                Text("还没有项目。")
            } else if missing.isEmpty {
                Text("每个项目都有下一步。")
            }
            ForEach(missing) { project in
                HStack {
                    Text(project.name)
                    Spacer()
                    Button("补一条") {
                        nextProject = project
                        nextTitle = ""
                    }
                }
            }
        }
    }

    private func move(_ delta: Int) {
        let next = step.rawValue + delta
        if next >= Step.done.rawValue {
            step = .done
        } else if let value = Step(rawValue: max(0, next)) {
            step = value
        }
    }

    private func load() async {
        loading = inbox.isEmpty && waiting.isEmpty && someday.isEmpty
        do {
            async let inboxItems = model.api.tasks(query: ["status": "inbox"])
            async let waitingItems = model.api.tasks(query: ["status": "waiting"])
            async let somedayItems = model.api.tasks(query: ["status": "someday"])
            async let nextItems = model.api.tasks(query: ["status": "next"])
            inbox = try await inboxItems
            waiting = try await waitingItems
            someday = try await somedayItems
            var counts: [String: Int] = [:]
            for task in try await nextItems {
                counts[task.projectId, default: 0] += 1
            }
            nextByProject = counts
            for task in inbox where projectChoice[task.id] == nil {
                projectChoice[task.id] = task.projectId
            }
            await model.refreshShell()
        } catch {
            model.handle(error)
        }
        loading = false
    }

    private func process(_ task: TaskItem, _ action: InboxAction, waitingOn: String?) async {
        busy = true
        defer { busy = false }
        do {
            _ = try await model.api.processInbox(
                id: task.id,
                action: action,
                waitingOn: waitingOn,
                projectId: projectChoice[task.id] ?? task.projectId
            )
            await load()
        } catch {
            model.handle(error)
        }
    }

    private func patch(_ id: String, _ body: [String: Any]) async {
        busy = true
        defer { busy = false }
        do {
            _ = try await model.api.updateTask(id: id, body: body)
            await load()
        } catch {
            model.handle(error)
        }
    }

    private func nudge(_ task: TaskItem) async {
        busy = true
        defer { busy = false }
        do {
            _ = try await model.api.nudgeWaiting(id: task.id)
            await load()
        } catch {
            model.handle(error)
        }
    }

    private func addNext(_ project: Project) async {
        let title = nextTitle.trimmingCharacters(in: .whitespacesAndNewlines)
        nextProject = nil
        guard !title.isEmpty else { return }
        do {
            _ = try await model.api.createTask([
                "title": title,
                "projectId": project.id,
                "status": "next",
            ])
            await load()
        } catch {
            model.handle(error)
        }
    }
}
