import SwiftUI

struct RootView: View {
    @Environment(AppModel.self) private var model

    var body: some View {
        Group {
            switch model.phase {
            case .checking:
                ProgressView("正在打开 GTD…")
            case .signedOut:
                LoginView()
            case .signedIn:
                MainTabView()
            case .unreachable(let message):
                ContentUnavailableView {
                    Label("连不上服务器", systemImage: "wifi.exclamationmark")
                } description: {
                    Text(message)
                } actions: {
                    Button("重试") {
                        Task { await model.bootstrap() }
                    }
                    .buttonStyle(.borderedProminent)
                    Button("更换服务器") {
                        model.phase = .signedOut
                    }
                }
            }
        }
        .dismissesKeyboard()
        .alert("出错了", isPresented: Binding(
            get: { model.alertMessage != nil },
            set: { if !$0 { model.alertMessage = nil } }
        )) {
            Button("好", role: .cancel) { model.alertMessage = nil }
        } message: {
            Text(model.alertMessage ?? "")
        }
    }
}
