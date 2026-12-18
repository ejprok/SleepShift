import Foundation
import UserNotifications

/// Local notifications that support the alarms: a nudge to check in after each
/// alarm, and an optional wind-down reminder the night before.
enum ReminderScheduler {
    static let checkInDelayMinutes = 20
    static let windDownLeadMinutes = 30
    private static let prefix = "sleepshift."

    static func requestAuthorization() async -> Bool {
        (try? await UNUserNotificationCenter.current().requestAuthorization(options: [.alert, .sound, .badge])) ?? false
    }

    static func isAuthorized() async -> Bool {
        let settings = await UNUserNotificationCenter.current().notificationSettings()
        return settings.authorizationStatus == .authorized || settings.authorizationStatus == .provisional
    }

    static func reschedule(mornings: [QueuedAlarm], plan: ShiftPlan, windDown: Bool, now: Date = .now) async {
        let center = UNUserNotificationCenter.current()
        await clearAll()
        guard await isAuthorized() else { return }

        for morning in mornings {
            // Check-in nudge.
            let nudge = morning.date.addingTimeInterval(Double(checkInDelayMinutes * 60))
            if nudge > now {
                let content = UNMutableNotificationContent()
                content.title = "Good morning ☀️"
                content.body = "Did you get up? Tap to check in. It only takes a second."
                content.sound = .default
                content.userInfo = ["action": "checkIn"]
                await add(center, id: "checkin.\(morning.id)", content: content, at: nudge)
            }

            // Wind-down reminder before the bedtime that supports this morning.
            guard windDown else { continue }
            let sleepAt = morning.date.addingTimeInterval(-Double(plan.sleepMinutes * 60))
            let remindAt = sleepAt.addingTimeInterval(-Double(windDownLeadMinutes * 60))
            if remindAt > now {
                let content = UNMutableNotificationContent()
                content.title = "Time to wind down"
                content.body = "Aim to be asleep by \(sleepAt.formatted(date: .omitted, time: .shortened)). Your alarm is set for \(morning.date.formatted(date: .omitted, time: .shortened))."
                content.sound = .default
                await add(center, id: "winddown.\(morning.id)", content: content, at: remindAt)
            }
        }
    }

    static func clearAll() async {
        let center = UNUserNotificationCenter.current()
        let pending = await center.pendingNotificationRequests()
        let ids = pending.map(\.identifier).filter { $0.hasPrefix(prefix) }
        center.removePendingNotificationRequests(withIdentifiers: ids)
    }

    static func removeCheckInNudge(for morningID: UUID) {
        let center = UNUserNotificationCenter.current()
        let id = prefix + "checkin.\(morningID)"
        center.removePendingNotificationRequests(withIdentifiers: [id])
        center.removeDeliveredNotifications(withIdentifiers: [id])
    }

    private static func add(_ center: UNUserNotificationCenter, id: String, content: UNNotificationContent, at date: Date) async {
        let comps = Calendar.current.dateComponents([.year, .month, .day, .hour, .minute, .second], from: date)
        let trigger = UNCalendarNotificationTrigger(dateMatching: comps, repeats: false)
        try? await center.add(UNNotificationRequest(identifier: prefix + id, content: content, trigger: trigger))
    }
}
