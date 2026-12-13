import Foundation
import UserNotifications

@MainActor
public final class NotificationService {
    public var enabled: Bool
    private var authorized: Bool?

    public init(enabled: Bool = true) {
        self.enabled = enabled
    }

    /// UNUserNotificationCenter requires a proper app bundle (not available to the CLI).
    private var available: Bool {
        Bundle.main.bundleURL.pathExtension == "app" && Bundle.main.bundleIdentifier != nil
    }

    public func post(title: String, body: String) {
        guard enabled, available else { return }
        Task {
            let center = UNUserNotificationCenter.current()
            if authorized == nil {
                authorized = (try? await center.requestAuthorization(options: [.alert, .sound])) ?? false
            }
            guard authorized == true else { return }
            let content = UNMutableNotificationContent()
            content.title = title
            content.body = body
            try? await center.add(UNNotificationRequest(identifier: UUID().uuidString, content: content, trigger: nil))
        }
    }
}
