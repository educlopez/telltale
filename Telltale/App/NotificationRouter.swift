import Foundation
import UserNotifications

/// Opens the right place when the user clicks one of Telltale's notifications: the failed routine,
/// or Running Now for a headless browser left running.
final class NotificationRouter: NSObject, UNUserNotificationCenterDelegate {
    static let shared = NotificationRouter()

    /// Selects a sidebar item and brings the main window forward. Set by the main window.
    private var handler: ((String) -> Void)?
    /// A click that arrived before the window set its handler, such as one that launched the app.
    private var pending: String?

    /// Call once at launch, before any notification can be clicked.
    func install() {
        UNUserNotificationCenter.current().delegate = self
    }

    func setHandler(_ handler: @escaping (String) -> Void) {
        self.handler = handler
        if let pending {
            self.pending = nil
            handler(pending)
        }
    }

    /// The sidebar selection a notification points at.
    nonisolated static func target(of userInfo: [AnyHashable: Any]) -> String? {
        (userInfo["selection"] as? String) ?? (userInfo["label"] as? String)
    }

    nonisolated func userNotificationCenter(_ center: UNUserNotificationCenter, didReceive response: UNNotificationResponse) async {
        guard let target = Self.target(of: response.notification.request.content.userInfo) else { return }
        await route(target)
    }

    /// Shows the banner even while Telltale is the frontmost app.
    nonisolated func userNotificationCenter(_ center: UNUserNotificationCenter, willPresent notification: UNNotification) async -> UNNotificationPresentationOptions {
        [.banner, .sound]
    }

    private func route(_ target: String) {
        if let handler {
            handler(target)
        } else {
            pending = target
        }
    }
}
