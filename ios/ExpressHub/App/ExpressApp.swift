import SwiftUI
import BackgroundTasks

@main
struct ExpressApp: App {
    @Environment(\.scenePhase) private var phase
    @State private var model: AppModel?
    @State private var problem = ""

    var body: some Scene {
        WindowGroup {
            Group {
                if let model {
                    RootView()
                        .environment(model)
                        .id(model.config.scope)
                } else if problem.isEmpty {
                    ProgressView("正在打开本机记录…")
                } else {
                    VStack(spacing:18) {
                        Text(problem)
                        Button("重试") { Task { await launch() } }
                    }.padding()
                }
            }
            .task { await launch() }
            .onChange(of:phase) { _,next in
                if next == .active { Task { await model?.foreground() } }
            }
        }
        .backgroundTask(.appRefresh(Alerts.refreshTask)) {
            if let model = await MainActor.run(body:{ self.model }) {
                await model.background()
            } else {
                do {
                    let db = try Database()
                    let service = try await AppModel(db:db,vault:Vault())
                    await service.background()
                } catch { return }
            }
        }
    }
    @MainActor private func launch() async {
        if model != nil { return }
        problem = ""
        do {
            var vault = Vault()
            var temporary = false
            #if DEBUG
            if ProcessInfo.processInfo.arguments.contains("-isolatedUITest") ||
                ProcessInfo.processInfo.environment["XCTestConfigurationFilePath"] != nil || NSClassFromString("XCTestCase") != nil {
                vault = Vault("com.expresshub.app.uitest."+uuid())
                temporary = true
            }
            #endif
            let memory = temporary
            let db = try await Task.detached { try Database(memory:memory) }.value
            let instance = try AppModel(db:db,vault:vault)
            try await instance.load()
            model = instance
            if phase == .active { await instance.foreground() }
        } catch {
            problem = error.localizedDescription
        }
    }
}
