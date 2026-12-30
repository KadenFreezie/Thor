import UserNotifications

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
                let when = UNTimeIntervalNotificationTrigger(timeInterval: max(1, at.timeIntervalSinceNow), repeats: false)
                center.add(UNNotificationRequest(identifier: one.id, content: words, trigger: when))
            }
        }
    }
}
