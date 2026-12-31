import Foundation
import BackgroundTasks
import UserNotifications
import Network

enum Alerts {
    static let refreshTask = "com.expresshub.app.refresh"
    static func allow() async -> Bool {
        (try? await UNUserNotificationCenter.current().requestAuthorization(options:[.alert,.sound,.badge])) ?? false
    }
    static func send(_ notice: Notice) async {
        let center = UNUserNotificationCenter.current()
        let settings = await center.notificationSettings()
        guard [.authorized,.provisional,.ephemeral].contains(settings.authorizationStatus) else { return }
        let value = UNMutableNotificationContent()
        value.title = "快递聚合助手"
        value.body = notice.text
        value.sound = .default
        value.userInfo = ["item":notice.id]
        try? await center.add(UNNotificationRequest(identifier:notice.id,content:value,trigger:nil))
    }
    static func schedule(_ hub: Hub) async throws {
        BGTaskScheduler.shared.cancel(taskRequestWithIdentifier:refreshTask)
        guard hub.on("bg_refresh_enabled",false) else { return }
        let job = BGAppRefreshTaskRequest(identifier:refreshTask)
        job.earliestBeginDate = .now.addingTimeInterval(30*60)
        try await BGTaskScheduler.shared.submitTaskRequest(job)
    }
}
@MainActor final class Connectivity {
    private let monitor = NWPathMonitor()
    private let queue = DispatchQueue(label:"com.expresshub.network")
    var wifi: Bool { monitor.currentPath.usesInterfaceType(.wifi) }
    var onAvailable: (() -> Void)?
    private var previous: Bool?
    init() {
        monitor.pathUpdateHandler = { [weak self] path in
            let wifi = path.usesInterfaceType(.wifi)
            let online = path.status == .satisfied
            Task { @MainActor [weak self] in
                guard let self else { return }
                guard online else { self.previous = nil; return }
                if self.previous != wifi {
                    self.previous = wifi
                    self.onAvailable?()
                }
            }
        }
        monitor.start(queue:queue)
    }
    deinit { monitor.cancel() }
}
