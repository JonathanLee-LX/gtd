import SwiftUI
import UIKit

struct SearchView: View {
    @Environment(AppModel.self) private var model
    @State private var query = ""
    @State private var tagID: String?
    @State private var tasks: [TaskItem] = []
    @State private var loading = false
    @State private var searched = false

    var body: some View {
        List {
            Section {
                TextField("搜索标题或备注", text: $query)
                    .textInputAutocapitalization(.never)
                    .autocorrectionDisabled()
                    .submitLabel(.search)
                    .onSubmit { Task { await search() } }
                Button("搜索") { Task { await search() } }
            }

            Section("标签") {
                ScrollView(.horizontal, showsIndicators: false) {
                    HStack {
                        ForEach(sortedTags) { tag in
                            Button(tag.name) {
                                tagID = tagID == tag.id ? nil : tag.id
                                Task { await search() }
                            }
                            .buttonStyle(.bordered)
                            .tint(tagID == tag.id ? .accentColor : .secondary)
                        }
                    }
                }
                Text("情境标签用普通标签，名字以 @ 开头。")
                    .font(.caption)
                    .foregroundStyle(.secondary)
            }

            if loading {
                ProgressView("搜索中…")
            } else if searched && tasks.isEmpty {
                Text("没有匹配的任务。").foregroundStyle(.secondary)
            }

            ForEach(tasks) { task in
                NavigationLink {
                    TaskDetailView(taskID: task.id)
                } label: {
                    TaskRowView(task: task)
                }
                .swipeActions {
                    Button("完成") {
                        Task {
                            do {
                                _ = try await model.api.completeTask(id: task.id)
                                UIImpactFeedbackGenerator(style: .medium).impactOccurred()
                                await search()
                            } catch {
                                model.handle(error)
                            }
                        }
                    }
                    .tint(.green)
                }
            }
        }
        .navigationTitle("搜索")
        .dismissesKeyboard()
        .task { await model.refreshShell() }
    }

    private var sortedTags: [Tag] {
        model.tags.sorted { lhs, rhs in
            let left = lhs.name.hasPrefix("@")
            let right = rhs.name.hasPrefix("@")
            if left != right { return left && !right }
            return lhs.name < rhs.name
        }
    }

    private func search() async {
        let q = query.trimmingCharacters(in: .whitespacesAndNewlines)
        guard !q.isEmpty || tagID != nil else {
            tasks = []
            searched = false
            return
        }
        loading = true
        searched = true
        defer { loading = false }
        do {
            var params = ["includeCompleted": "true"]
            if !q.isEmpty { params["q"] = q }
            if let tagID { params["tagId"] = tagID }
            tasks = try await model.api.tasks(query: params)
        } catch {
            model.handle(error)
        }
    }
}
