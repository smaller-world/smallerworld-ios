#if DEBUG
import CryptoKit
import UIKit
import UserNotifications

@MainActor
enum PushInvitationTestProbe {
    private static var tokenDigest = ""

    static func record(token: String) {
        tokenDigest = SHA256.hash(data: Data(token.utf8))
            .map { String(format: "%02x", $0) }.joined()
    }

    static func install(in window: UIWindow) {
        let button = UIButton(type: .system)
        button.translatesAutoresizingMaskIntoConstraints = false
        button.setTitle("Push test status", for: .normal)
        button.backgroundColor = .systemBackground
        button.accessibilityIdentifier = "push-test-status"
        button.addAction(UIAction { [weak button] _ in
            guard let button else { return }
            button.accessibilityValue = "Reading"
            Task { @MainActor in
                let identifier = await DeviceIdentifier.shared.get()
                let settings = await UNUserNotificationCenter.current().notificationSettings()
                let permission: String
                switch settings.authorizationStatus {
                case .notDetermined: permission = "notDetermined"
                case .authorized: permission = "authorized"
                default: permission = "status-\(settings.authorizationStatus.rawValue)"
                }
                button.accessibilityValue = "\(permission)|\(identifier)|\(tokenDigest)"
            }
        }, for: .touchUpInside)
        window.addSubview(button)
        NSLayoutConstraint.activate([
            button.topAnchor.constraint(equalTo: window.safeAreaLayoutGuide.topAnchor),
            button.trailingAnchor.constraint(equalTo: window.safeAreaLayoutGuide.trailingAnchor, constant: -8),
        ])
    }
}
#endif
