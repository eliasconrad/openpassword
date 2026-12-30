import AppKit
import Foundation
import UserNotifications

/// Tells the user that an agent is waiting while the vault is locked, the way 1Password
/// shows an unlock prompt for CLI requests. Clicking the notification opens the unlock screen.
/// The request cannot be authenticated while locked (token hashes are encrypted), so the
/// text is generic and notifications are throttled to one a minute.
@MainActor
final class AgentUnlockNotifier: NSObject, UNUserNotificationCenterDelegate {
    static let shared = AgentUnlockNotifier()
    private var lastNotified: Date = .distantPast
    private var authorized = false
    private var configured = false

    /// UserNotifications needs a real app bundle; `swift run` debug binaries have none.
    private var available: Bool { Bundle.main.bundleIdentifier != nil && Bundle.main.bundleURL.pathExtension == "app" }

    func configure() {
        guard available, !configured else { return }
        configured = true
        let center = UNUserNotificationCenter.current()
        center.delegate = self
        center.requestAuthorization(options: [.alert, .sound]) { granted, _ in
            Task { @MainActor in AgentUnlockNotifier.shared.authorized = granted }
        }
    }

    func agentWaitingWhileLocked() {
        AppLifecycle.shared.notifyStoreChanged()
        guard Date().timeIntervalSince(lastNotified) > 60 else { return }
        lastNotified = Date()
        guard available, authorized else { return }
        let content = UNMutableNotificationContent()
        content.title = "An agent is waiting"
        content.body = "Unlock OpenPassword to review the request. It waits for 2 minutes."
        content.sound = .default
        let request = UNNotificationRequest(identifier: "agent-waiting-locked", content: content, trigger: nil)
        UNUserNotificationCenter.current().add(request)
    }

    nonisolated func userNotificationCenter(_ center: UNUserNotificationCenter, didReceive response: UNNotificationResponse) async {
        await MainActor.run { AppLifecycle.shared.showMainWindow() }
    }

    nonisolated func userNotificationCenter(_ center: UNUserNotificationCenter, willPresent notification: UNNotification) async -> UNNotificationPresentationOptions {
        [.banner, .sound]
    }
}
