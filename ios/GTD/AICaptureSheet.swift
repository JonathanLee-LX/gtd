import SwiftUI

struct AICaptureSheet: View {
    @Environment(AppModel.self) private var model
    @Environment(\.dismiss) private var dismiss
    var onCommitted: () async -> Void

    @State private var text = ""
    @State private var drafts: [DraftRow] = []
    @State private var busy = false
    @State private var error: String?

    var body: some View {
        NavigationStack {
            Form {
                Section {
                    ZStack(alignment: .topLeading) {
                        if text.isEmpty {
                            Text("把要做的事写在这里，可以一次写好几条")
                                .foregroundStyle(.tertiary)
                                .padding(.top, 8)
                                .padding(.leading, 4)
                                .allowsHitTesting(false)
                        }
                        TextEditor(text: $text)
                            .frame(minHeight: 140)
                            .scrollContentBackground(.hidden)
                    }
                    Button("整理成任务") {
                        Task { await parse() }
                    }
                    .disabled(busy || text.trimmingCharacters(in: .whitespacesAndNewlines).isEmpty)
                } footer: {
                    Text("用现有的 AI 接口拆成草稿，确认后再写入。客户端不会设置 source。")
                }

                if let error {
                    Text(error).foregroundStyle(.red)
                }

                ForEach(drafts) { row in
                    Section(row.draft.title) {
                        if let notes = row.draft.notes, !notes.isEmpty {
                            Text(notes).foregroundStyle(.secondary)
                        }
                        Text("\(Labels.status(row.draft.status)) · \(Labels.priority(row.draft.priority))")
                            .font(.caption)
                        Button("写入") {
                            Task { await commit(row) }
                        }
                        .disabled(busy)
                    }
                }
            }
            .navigationTitle("智能记下")
            .dismissesKeyboard()
            .toolbar {
                ToolbarItem(placement: .cancellationAction) {
                    Button("关闭") { dismiss() }
                }
            }
            .overlay {
                if busy { ProgressView() }
            }
        }
    }

    private func parse() async {
        busy = true
        error = nil
        defer { busy = false }
        do {
            drafts = try await model.api.parseAI(text: text).map(DraftRow.init(draft:))
        } catch {
            self.error = error.localizedDescription
        }
    }

    private func commit(_ row: DraftRow) async {
        busy = true
        defer { busy = false }
        do {
            _ = try await model.api.commitAI(row.draft, projectId: nil)
            drafts.removeAll { $0.id == row.id }
            await onCommitted()
            if drafts.isEmpty { dismiss() }
        } catch {
            self.error = error.localizedDescription
        }
    }
}
