import Foundation
import UserNotifications

/// Tells about serious things on the road while another app is on screen. Only when the driver has asked for it.
@MainActor
final class RoadNotifier {
    /// Asks for permission. Returns whether notifications can be shown.
    static func ask() async -> Bool {
        (try? await UNUserNotificationCenter.current().requestAuthorization(options: [.alert, .sound])) ?? false
    }

    /// Something has been told and not been cleared yet.
    private(set) var hasSent = false

    func send(_ id: String, _ title: String, _ text: String) {
        hasSent = true
        deliver(id, title, text)
    }

    /// Replaced in tests.
    var deliver: (_ id: String, _ title: String, _ text: String) -> Void = { id, title, text in
        let content = UNMutableNotificationContent()
        content.title = title
        content.body = text
        content.sound = .default
        UNUserNotificationCenter.current().add(UNNotificationRequest(identifier: id, content: content, trigger: nil))
    }

    /// What has been told is of no use once the trip is over or the app is on screen again.
    func clear() {
        guard hasSent else { return }
        hasSent = false
        UNUserNotificationCenter.current().removeAllDeliveredNotifications()
    }
}
