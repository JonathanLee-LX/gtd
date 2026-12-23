import SwiftUI

struct MainTabView: View {
    @Environment(AppModel.self) private var model
    @State private var tab: TabID = .today

    private enum TabID: Hashable {
        case today, inbox, next, more
    }

    var body: some View {
        TabView(selection: $tab) {
            NavigationStack {
                FocusListView()
            }
            .tabItem { Label("今日", systemImage: "sun.max") }
            .tag(TabID.today)

            NavigationStack {
                StatusListView(status: .inbox)
            }
            .tabItem { Label("收件箱", systemImage: "tray") }
            .tag(TabID.inbox)

            NavigationStack {
                StatusListView(status: .next)
            }
            .tabItem { Label("下一步", systemImage: "checklist") }
            .tag(TabID.next)

            NavigationStack {
                MoreView()
            }
            .tabItem { Label("更多", systemImage: "ellipsis") }
            .tag(TabID.more)
        }
        .task { await model.refreshShell() }
    }
}

struct MoreView: View {
    @Environment(AppModel.self) private var model
    @State private var newProjectName = ""
    @State private var showNewProject = false

    var body: some View {
        List {
            Section("清单") {
                NavigationLink("已安排") { StatusListView(status: .scheduled) }
                NavigationLink("等待") { StatusListView(status: .waiting) }
                NavigationLink("将来") { StatusListView(status: .someday) }
                NavigationLink("周回顾") { ReviewView() }
                NavigationLink("搜索") { SearchView() }
                NavigationLink("设置") { SettingsView() }
            }

            Section("项目") {
                if model.activeProjects.isEmpty {
                    Text("还没有项目。").foregroundStyle(.secondary)
                }
                ForEach(model.activeProjects) { project in
                    NavigationLink(project.name) {
                        ProjectTasksView(project: project)
                    }
                }
                Button("新项目") { showNewProject = true }
            }

            Section {
                Button("退出", role: .destructive) {
                    Task { await model.signOut() }
                }
            }
        }
        .navigationTitle("更多")
        .refreshable { await model.refreshShell() }
        .alert("新项目", isPresented: $showNewProject) {
            TextField("项目名", text: $newProjectName)
            Button("取消", role: .cancel) { newProjectName = "" }
            Button("创建") {
                let name = newProjectName.trimmingCharacters(in: .whitespacesAndNewlines)
                newProjectName = ""
                guard !name.isEmpty else { return }
                Task {
                    do {
                        _ = try await model.api.createProject(name: name)
                        await model.refreshShell()
                    } catch {
                        model.handle(error)
                    }
                }
            }
        }
    }
}
