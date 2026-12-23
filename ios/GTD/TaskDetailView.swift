import PhotosUI
import SwiftUI
import UniformTypeIdentifiers
import UIKit

struct TaskDetailView: View {
    @Environment(AppModel.self) private var model
    @Environment(\.dismiss) private var dismiss
    let taskID: String

    @State private var task: TaskItem?
    @State private var title = ""
    @State private var notes = ""
    @State private var waitingOn = ""
    @State private var status = TaskStatus.inbox
    @State private var priority = TaskPriority.none
    @State private var dueAt = ""
    @State private var projectId = ""
    @State private var parentId = ""
    @State private var selectedTagIDs: Set<String> = []
    @State private var newTag = ""
    @State private var parents: [TaskItem] = []
    @State private var activities: [ActivityItem] = []
    @State private var attachments: [AttachmentItem] = []
    @State private var usage: AttachmentUsage?
    @State private var saveState = "已保存"
    @State private var titleError = false
    @State private var photoItem: PhotosPickerItem?
    @State private var showPhotoPicker = false
    @State private var showAttachmentChoices = false
    @State private var importing = false
    @State private var uploading = false
    @State private var attachmentError: String?
    @State private var preview: AttachmentItem?
    @State private var previewImage: UIImage?
    @State private var saveTask: Task<Void, Never>?
    @State private var loaded = false
    @State private var deleting = false

    var body: some View {
        Form {
            if let task {
                Section {
                    TextField("标题", text: $title, axis: .vertical)
                        .lineLimit(1...4)
                        .submitLabel(.done)
                        .onSubmit { Keyboard.dismiss() }
                        .onChange(of: title) { _, _ in scheduleTextSave() }
                    if titleError {
                        Text("标题不能为空").font(.caption).foregroundStyle(.red)
                    }
                    Text(saveState)
                        .font(.caption)
                        .foregroundStyle(saveState.contains("失败") ? .red : .secondary)
                }

                Section("备注") {
                    ZStack(alignment: .topLeading) {
                        if notes.isEmpty {
                            Text("补充上下文、链接或等待原因")
                                .foregroundStyle(.tertiary)
                                .padding(.top, 8)
                                .allowsHitTesting(false)
                        }
                        TextEditor(text: $notes)
                            .frame(minHeight: 120)
                            .scrollContentBackground(.hidden)
                            .onChange(of: notes) { _, _ in scheduleTextSave() }
                    }
                    if showsNotesPreview {
                        Text(markdown(notes))
                            .font(.subheadline)
                            .foregroundStyle(.secondary)
                    }
                }

                Section("属性") {
                    Picker("状态", selection: $status) {
                        ForEach(TaskStatus.allCases) { item in
                            Text(item.label).tag(item)
                        }
                    }
                    .onChange(of: status) { _, _ in Task { await saveNow() } }

                    Picker("优先级", selection: $priority) {
                        ForEach(TaskPriority.allCases) { item in
                            Text(item.label).tag(item)
                        }
                    }
                    .onChange(of: priority) { _, _ in Task { await saveNow() } }

                    Picker("项目", selection: $projectId) {
                        ForEach(model.projects.filter { $0.archivedAt == nil || $0.id == projectId }) { project in
                            Text(project.name).tag(project.id)
                        }
                    }
                    .onChange(of: projectId) { _, _ in Task { await saveNow() } }

                    Toggle("截止日期", isOn: dueEnabled)
                    if !dueAt.isEmpty {
                        DatePicker(
                            "日期",
                            selection: dueDate,
                            displayedComponents: .date
                        )
                        .environment(\.locale, Locale(identifier: "zh_CN"))
                        .environment(\.timeZone, TimeZone(identifier: Labels.timeZone) ?? .current)
                    }

                    TextField("在等谁", text: $waitingOn)
                        .submitLabel(.done)
                        .onSubmit { Keyboard.dismiss() }
                        .onChange(of: waitingOn) { _, _ in scheduleTextSave() }

                    Picker("父任务", selection: $parentId) {
                        Text("无").tag("")
                        ForEach(parents.filter { $0.id != task.id }) { item in
                            Text(item.title).tag(item.id)
                        }
                    }
                    .onChange(of: parentId) { _, _ in Task { await saveNow() } }
                }

                Section("标签") {
                    ForEach(model.tags) { tag in
                        Button {
                            if selectedTagIDs.contains(tag.id) {
                                selectedTagIDs.remove(tag.id)
                            } else {
                                selectedTagIDs.insert(tag.id)
                            }
                            Task { await saveNow() }
                        } label: {
                            HStack {
                                Text(tag.name)
                                Spacer()
                                if selectedTagIDs.contains(tag.id) {
                                    Image(systemName: "checkmark")
                                }
                            }
                        }
                        .foregroundStyle(.primary)
                    }
                    HStack {
                        TextField("新标签，情境可用 @电脑", text: $newTag)
                            .textInputAutocapitalization(.never)
                            .submitLabel(.done)
                            .onSubmit { Task { await addTag() } }
                        Button("添加") { Task { await addTag() } }
                            .disabled(newTag.trimmingCharacters(in: .whitespaces).isEmpty)
                    }
                }

                Section("附件") {
                    if let usage {
                        Text("本任务 \(attachments.count) 个 · 全部 \(usage.count) 个")
                            .font(.caption)
                            .foregroundStyle(.secondary)
                    }
                    ForEach(attachments) { item in
                        Button {
                            Task { await open(item) }
                        } label: {
                            HStack {
                                Image(systemName: item.kind == "image" ? "photo" : "doc")
                                VStack(alignment: .leading) {
                                    Text(item.fileName ?? "附件")
                                    Text(Labels.fileSize(item.size)).font(.caption).foregroundStyle(.secondary)
                                }
                            }
                        }
                        .swipeActions {
                            Button("删除", role: .destructive) {
                                Task { await deleteAttachment(item) }
                            }
                        }
                    }
                    if uploading {
                        HStack {
                            ProgressView()
                            Text("正在上传…")
                                .foregroundStyle(.secondary)
                        }
                    }
                    if let attachmentError {
                        Text(attachmentError)
                            .font(.caption)
                            .foregroundStyle(.red)
                    }
                    Button {
                        Keyboard.dismiss()
                        showAttachmentChoices = true
                    } label: {
                        Label("添加附件", systemImage: "paperclip")
                            .frame(maxWidth: .infinity, alignment: .leading)
                            .contentShape(Rectangle())
                    }
                    .buttonStyle(.borderless)
                    .disabled(uploading)
                }

                Section("活动") {
                    if activities.isEmpty {
                        Text("还没有活动。").foregroundStyle(.secondary)
                    }
                    ForEach(activities) { item in
                        VStack(alignment: .leading, spacing: 2) {
                            Text(item.summary)
                            Text("\(Labels.source(item.actorType)) · \(Labels.activityTime(item.createdAt))")
                                .font(.caption)
                                .foregroundStyle(.secondary)
                        }
                    }
                }

                Section {
                    if let source = task.source {
                        LabeledContent("来源", value: Labels.source(source))
                    }
                    Button("完成") {
                        Task { await complete() }
                    }
                    Button("删除", role: .destructive) {
                        Task { await deleteTask() }
                    }
                    .disabled(deleting)
                }
            } else {
                ProgressView("打开任务…")
            }
        }
        .navigationTitle("任务")
        .navigationBarTitleDisplayMode(.inline)
        .dismissesKeyboard()
        .toolbar(.hidden, for: .tabBar)
        .task { await load() }
        .onDisappear {
            saveTask?.cancel()
            Task { await saveNow() }
        }
        .confirmationDialog("添加附件", isPresented: $showAttachmentChoices, titleVisibility: .visible) {
            Button("从相册选择") { presentPhotoPicker() }
            Button("选择 PDF") { presentPDFImporter() }
            Button("取消", role: .cancel) {}
        }
        .photosPicker(isPresented: $showPhotoPicker, selection: $photoItem, matching: .images)
        .onChange(of: photoItem) { _, item in
            guard let item else { return }
            Task { await uploadPhoto(item) }
        }
        .fileImporter(isPresented: $importing, allowedContentTypes: [.pdf]) { result in
            Task { await uploadPDF(result) }
        }
        .sheet(item: $preview) { item in
            NavigationStack {
                Group {
                    if let previewImage {
                        Image(uiImage: previewImage)
                            .resizable()
                            .scaledToFit()
                            .padding()
                    } else {
                        Text(item.fileName ?? "附件")
                    }
                }
                .navigationTitle(item.fileName ?? "附件")
                .toolbar {
                    ToolbarItem(placement: .cancellationAction) {
                        Button("关闭") { preview = nil }
                    }
                }
            }
        }
    }

    private var dueEnabled: Binding<Bool> {
        Binding(
            get: { !dueAt.isEmpty },
            set: { enabled in
                dueAt = enabled ? (dueAt.isEmpty ? Labels.todayYMD() : dueAt) : ""
                Task { await saveNow() }
            }
        )
    }

    private var dueDate: Binding<Date> {
        Binding(
            get: { Labels.date(fromYMD: dueAt) ?? Date() },
            set: { date in
                dueAt = Labels.todayYMD(now: date)
                Task { await saveNow() }
            }
        )
    }

    private var showsNotesPreview: Bool {
        let trimmed = notes.trimmingCharacters(in: .whitespacesAndNewlines)
        guard !trimmed.isEmpty else { return false }
        return trimmed.contains("*")
            || trimmed.contains("`")
            || trimmed.contains("[")
            || trimmed.contains("#")
            || trimmed.contains("_")
    }

    private func markdown(_ text: String) -> AttributedString {
        (try? AttributedString(markdown: text, options: .init(interpretedSyntax: .inlineOnlyPreservingWhitespace)))
            ?? AttributedString(text)
    }

    private func presentPhotoPicker() {
        Keyboard.dismiss()
        Task { @MainActor in
            try? await Task.sleep(for: .milliseconds(350))
            showPhotoPicker = true
        }
    }

    private func presentPDFImporter() {
        Keyboard.dismiss()
        Task { @MainActor in
            try? await Task.sleep(for: .milliseconds(350))
            importing = true
        }
    }

    private func load() async {
        do {
            let loadedTask = try await model.api.task(id: taskID)
            apply(loadedTask)
            loaded = true
            async let parentList = model.api.tasks()
            async let activityList = model.api.activity(taskId: taskID)
            async let attachmentList = model.api.attachments(taskId: taskID)
            parents = try await parentList
            activities = try await activityList
            let files = try await attachmentList
            attachments = files.items
            usage = files.usage
        } catch {
            model.handle(error)
        }
    }

    private func apply(_ item: TaskItem) {
        task = item
        title = item.title
        notes = item.notes ?? ""
        waitingOn = item.waitingOn ?? ""
        status = TaskStatus(rawValue: item.status) ?? .inbox
        priority = TaskPriority(rawValue: item.priority) ?? .none
        dueAt = item.dueAt ?? ""
        projectId = item.projectId
        parentId = item.parentId ?? ""
        selectedTagIDs = Set(item.tags.map(\.id))
    }

    private func scheduleTextSave() {
        guard loaded else { return }
        saveTask?.cancel()
        saveTask = Task {
            try? await Task.sleep(for: .milliseconds(800))
            guard !Task.isCancelled else { return }
            await saveNow()
        }
    }

    private func saveNow() async {
        guard loaded, let task else { return }
        let trimmed = title.trimmingCharacters(in: .whitespacesAndNewlines)
        if trimmed.isEmpty {
            titleError = true
            return
        }
        titleError = false
        let due = dueAt.trimmingCharacters(in: .whitespacesAndNewlines)
        if !due.isEmpty && Labels.date(fromYMD: due) == nil {
            saveState = "截止日期无效"
            return
        }
        let body: [String: Any] = [
            "title": trimmed,
            "notes": notes,
            "status": status.rawValue,
            "priority": priority.rawValue,
            "projectId": projectId,
            "dueAt": due.isEmpty ? NSNull() : due,
            "waitingOn": waitingOn.trimmingCharacters(in: .whitespacesAndNewlines).isEmpty
                ? NSNull()
                : waitingOn.trimmingCharacters(in: .whitespacesAndNewlines),
            "parentId": parentId.isEmpty ? NSNull() : parentId,
            "tagIds": Array(selectedTagIDs),
        ]
        if trimmed == task.title,
           notes == (task.notes ?? ""),
           status.rawValue == task.status,
           priority.rawValue == task.priority,
           projectId == task.projectId,
           due == (task.dueAt ?? ""),
           waitingOn == (task.waitingOn ?? ""),
           parentId == (task.parentId ?? ""),
           selectedTagIDs == Set(task.tags.map(\.id)) {
            return
        }
        saveState = "保存中…"
        let submitted = currentDraftFingerprint()
        do {
            let updated = try await model.api.updateTask(id: task.id, body: body)
            self.task = updated
            if currentDraftFingerprint() == submitted {
                apply(updated)
            } else {
                scheduleTextSave()
            }
            saveState = "已保存"
            activities = (try? await model.api.activity(taskId: task.id)) ?? activities
        } catch {
            saveState = "保存失败 · 重试"
            model.handle(error)
        }
    }

    private func addTag() async {
        let name = newTag.trimmingCharacters(in: .whitespacesAndNewlines)
        guard !name.isEmpty else { return }
        do {
            let tag = try await model.api.createTag(name: name)
            await model.refreshShell()
            selectedTagIDs.insert(tag.id)
            newTag = ""
            await saveNow()
        } catch {
            model.handle(error)
        }
    }

    private func complete() async {
        await saveNow()
        do {
            _ = try await model.api.completeTask(id: taskID)
            loaded = false
            saveTask?.cancel()
            UIImpactFeedbackGenerator(style: .medium).impactOccurred()
            dismiss()
        } catch {
            model.handle(error)
        }
    }

    private func currentDraftFingerprint() -> String {
        [
            title,
            notes,
            status.rawValue,
            priority.rawValue,
            projectId,
            dueAt,
            waitingOn,
            parentId,
            selectedTagIDs.sorted().joined(separator: ","),
        ].joined(separator: "\u{1e}")
    }

    private func deleteTask() async {
        // 连点会发出第二次 DELETE。第一次成功后，第二次会 404；
        // 若把这次失败当成任务还在，就会重新打开自动保存并 PATCH 已删除的任务。
        guard !deleting else { return }
        deleting = true
        // 删除进行中先停自动保存，避免和 DELETE 抢同一条任务。
        saveTask?.cancel()
        loaded = false
        do {
            try await model.api.deleteTask(id: taskID)
            dismiss()
        } catch let error as APIClientError where error.isNotFound {
            // 任务已经不在了，按删除成功处理，不要再保存。
            dismiss()
        } catch {
            // 删除失败时任务还在，必须重新打开自动保存，并补上刚才取消的那次保存。
            deleting = false
            loaded = true
            scheduleTextSave()
            model.handle(error)
        }
    }

    private func uploadPhoto(_ item: PhotosPickerItem) async {
        uploading = true
        attachmentError = nil
        defer {
            uploading = false
            photoItem = nil
        }
        do {
            guard let data = try await item.loadTransferable(type: Data.self) else {
                attachmentError = "读不到这张图片"
                return
            }
            let mime = mimeForImage(data)
            _ = try await model.api.uploadAttachment(
                taskId: taskID,
                fileName: "photo.\(mime == "image/png" ? "png" : "jpg")",
                mime: mime,
                data: data
            )
            let files = try await model.api.attachments(taskId: taskID)
            attachments = files.items
            usage = files.usage
        } catch {
            attachmentError = error.localizedDescription
            model.handle(error)
        }
    }

    private func uploadPDF(_ result: Result<URL, Error>) async {
        if case .failure(let error) = result, isPickerCancel(error) { return }
        uploading = true
        attachmentError = nil
        defer { uploading = false }
        do {
            let url = try result.get()
            let accessed = url.startAccessingSecurityScopedResource()
            defer { if accessed { url.stopAccessingSecurityScopedResource() } }
            let data = try Data(contentsOf: url)
            _ = try await model.api.uploadAttachment(
                taskId: taskID,
                fileName: url.lastPathComponent,
                mime: "application/pdf",
                data: data
            )
            let files = try await model.api.attachments(taskId: taskID)
            attachments = files.items
            usage = files.usage
        } catch {
            attachmentError = error.localizedDescription
            model.handle(error)
        }
    }

    private func deleteAttachment(_ item: AttachmentItem) async {
        do {
            try await model.api.deleteAttachment(taskId: taskID, attachmentId: item.id)
            attachments.removeAll { $0.id == item.id }
        } catch {
            model.handle(error)
        }
    }

    private func open(_ item: AttachmentItem) async {
        do {
            let data = try await model.api.attachmentData(path: item.contentUrl)
            if item.kind == "image", let image = UIImage(data: data) {
                previewImage = image
            } else {
                previewImage = nil
            }
            preview = item
        } catch {
            model.handle(error)
        }
    }

    private func isPickerCancel(_ error: Error) -> Bool {
        let nsError = error as NSError
        return nsError.domain == NSCocoaErrorDomain && nsError.code == NSUserCancelledError
    }

    private func mimeForImage(_ data: Data) -> String {
        if data.starts(with: [0x89, 0x50, 0x4E, 0x47]) { return "image/png" }
        if data.starts(with: [0x47, 0x49, 0x46]) { return "image/gif" }
        return "image/jpeg"
    }
}
