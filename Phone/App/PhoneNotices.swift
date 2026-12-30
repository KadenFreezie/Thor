import SwiftUI
import UserNotifications

/// A reminder's notification that was tapped: the channel to open.
@MainActor @Observable
final class PhoneTapped: NSObject, UNUserNotificationCenterDelegate {
    static let shared = PhoneTapped()
    var channel: String?

    nonisolated func userNotificationCenter(_ center: UNUserNotificationCenter, didReceive response: UNNotificationResponse) async {
        guard let id = response.notification.request.content.userInfo["channel"] as? String else { return }
        await MainActor.run { channel = id }
    }

    /// A reminder also shows while Thor is open.
    nonisolated func userNotificationCenter(_ center: UNUserNotificationCenter, willPresent notification: UNNotification) async -> UNNotificationPresentationOptions {
        [.banner, .sound]
    }
}

/// Reminders as the phone's own notifications, so that they come also while Thor is closed.
enum PhoneNotices {
    static func schedule(_ reminders: [Reminder], early: Int) {
        let center = UNUserNotificationCenter.current()
        center.removeAllPendingNotificationRequests()
        let coming = reminders.filter { $0.start > Date() }.prefix(40)
        guard !coming.isEmpty else { return }
        center.requestAuthorization(options: [.alert, .sound]) { allowed, _ in
            guard allowed else { return }
            for one in coming {
                let words = UNMutableNotificationContent()
                words.title = one.title
                let at = max(Date().addingTimeInterval(5), one.start.addingTimeInterval(Double(early) * -60))
                words.body = one.words(at: at)
                words.sound = .default
                if let channel = one.channel { words.userInfo = ["channel": channel.id] }
                let when = UNTimeIntervalNotificationTrigger(timeInterval: max(1, at.timeIntervalSinceNow), repeats: false)
                center.add(UNNotificationRequest(identifier: one.id, content: words, trigger: when))
            }
        }
    }
}
