#if DEBUG
import UIKit
import UserNotifications
import WebKit

@MainActor
enum NotificationTestSetup {
    static func resetForNewRun() async {
        guard ProcessInfo.processInfo.environment["TEST_RECIPIENT"] != nil else { return }

        let store = SmallerWorld.websiteDataStore
        await store.removeData(ofTypes: WKWebsiteDataStore.allWebsiteDataTypes(), modifiedSince: .distantPast)
        let center = UNUserNotificationCenter.current()
        let pending = await center.pendingNotificationRequests()
        let delivered = await center.deliveredNotifications()
        center.removePendingNotificationRequests(
            withIdentifiers: pending.map(\.identifier).filter { $0.hasPrefix("Orbit test ") }
        )
        center.removeDeliveredNotifications(
            withIdentifiers: delivered.map(\.request.identifier).filter { $0.hasPrefix("Orbit test ") }
        )
    }

    static func install(in window: UIWindow) {
        let environment = ProcessInfo.processInfo.environment
        guard let target = environment["TEST_NOTIFICATION_TARGET"],
            let title = environment["TEST_NOTIFICATION_TITLE"] else { return }

        let button = UIButton(type: .system)
        button.frame = CGRect(x: 20, y: 100, width: 280, height: 48)
        button.backgroundColor = .systemBackground
        button.setTitle("Schedule notification", for: .normal)
        button.accessibilityIdentifier = "notification-test-schedule"
        button.addAction(UIAction { [weak button] _ in
            Task { @MainActor in
                guard let button, button.isEnabled else { return }
                button.isEnabled = false
                button.accessibilityValue = "Checking notification settings"
                let center = UNUserNotificationCenter.current()
                var settings = await center.notificationSettings()
                if settings.authorizationStatus == .notDetermined || settings.authorizationStatus == .provisional {
                    button.accessibilityValue = "Requesting notification authorization"
                    do {
                        _ = try await center.requestAuthorization(options: [.alert])
                    } catch {
                        button.accessibilityValue = "Notification authorization request failed. \(error.localizedDescription)"
                        return
                    }
                    settings = await center.notificationSettings()
                }
                let settingsPath = "Settings > Notifications > smaller world"
                switch settings.authorizationStatus {
                case .denied:
                    button.accessibilityValue = "Notification permission is denied. Turn on Allow Notifications in \(settingsPath)."
                    return
                case .provisional:
                    button.accessibilityValue = "Notifications have provisional authorization. Enable Allow Notifications and Banners in \(settingsPath)."
                    return
                case .authorized:
                    break
                default:
                    button.accessibilityValue = "Full notification permission is required. Check Allow Notifications in \(settingsPath)."
                    return
                }
                guard settings.alertSetting == .enabled, settings.alertStyle != .none else {
                    button.accessibilityValue = "Notification banners are disabled. Enable Banners under Alerts in \(settingsPath)."
                    return
                }
                button.accessibilityValue = "Scheduling notification"
                let content = UNMutableNotificationContent()
                content.title = title
                content.body = "Open post"
                content.userInfo = ["target_url": target]
                let trigger = UNTimeIntervalNotificationTrigger(timeInterval: 12, repeats: false)
                do {
                    try await center.add(UNNotificationRequest(identifier: title, content: content, trigger: trigger))
                    button.setTitle("Scheduled", for: .normal)
                    button.accessibilityValue = "Scheduled"
                } catch {
                    button.accessibilityValue = "Could not schedule the local notification. \(error.localizedDescription)"
                }
            }
        }, for: .touchUpInside)
        window.addSubview(button)
    }
}
#endif
