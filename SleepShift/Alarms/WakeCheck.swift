import AlarmKit
import Foundation
import UserNotifications

/// The "Still up?" check: a few minutes after "I'm up", a notification asks you to confirm.
/// If nobody answers, a backup alarm rings, which is how most people catch themselves
/// drifting back to sleep.
enum WakeCheck {
    static let askAfterMinutes = 3
    static let ringAfterMinutes = 7
    static let category = "sleepshift.stillup"
    static let confirmAction = "sleepshift.stillup.yes"

    static func registerCategory() {
        let yes = UNNotificationAction(identifier: confirmAction, title: "I'm up", options: [], icon: .init(systemImageName: "sun.max.fill"))
        let cat = UNNotificationCategory(identifier: category, actions: [yes], intentIdentifiers: [])
        UNUserNotificationCenter.current().setNotificationCategories([cat])
    }

    /// Called when any SleepShift alarm's "I'm up" is tapped.
    static func alarmStopped(_ alarmID: UUID, askAfter: TimeInterval? = nil) async {
        let morningID = AlarmLog.morningID(for: alarmID)
        guard AlarmLog.queue.contains(where: { $0.id == morningID }) else { return } // test alarm
        let act = AlarmLog.activity[morningID] ?? AlarmActivity()

        if act.recheckAlarmID == alarmID {
            // The backup rang, so the "Still up?" question went unanswered.
            AlarmLog.update(morningID: morningID) { $0.recheckRang = true }
            removeNotification(morningID)
            return
        }
        guard AlarmPrefs.wakeCheck, act.recheckAlarmID == nil, act.confirmedUp != true else { return }

        let recheckID = UUID()
        AlarmLog.link(alarmID: recheckID, to: morningID)
        AlarmLog.update(morningID: morningID) { $0.recheckAlarmID = recheckID }
        let ringAt = Date.now.addingTimeInterval(Double(ringAfterMinutes * 60))
        _ = try? await AlarmManager.shared.schedule(
            id: recheckID,
            configuration: AlarmFactory.configuration(id: recheckID, date: ringAt, title: "Still up? Tap I'm up", allowSnooze: false))

        let content = UNMutableNotificationContent()
        content.title = "Still up?"
        content.body = "Tap I'm up so SleepShift doesn't ring again at \(ringAt.formatted(date: .omitted, time: .shortened))."
        content.sound = .default
        content.interruptionLevel = .timeSensitive
        content.categoryIdentifier = category
        content.userInfo = ["action": "stillUp", "morningID": morningID.uuidString]
        let delay = askAfter ?? Double(askAfterMinutes * 60)
        let request = UNNotificationRequest(identifier: notificationID(morningID), content: content,
                                            trigger: UNTimeIntervalNotificationTrigger(timeInterval: delay, repeats: false))
        try? await UNUserNotificationCenter.current().add(request)
    }

    /// "I'm up" from the notification: cancel the backup alarm.
    static func confirm(morningID: UUID) {
        let act = AlarmLog.activity[morningID]
        if let recheck = act?.recheckAlarmID, act?.recheckRang != true {
            try? AlarmManager.shared.cancel(id: recheck)
        }
        AlarmLog.update(morningID: morningID) { $0.confirmedUp = true }
        removeNotification(morningID)
    }

    private static func notificationID(_ morningID: UUID) -> String { "sleepshift.stillup.\(morningID)" }

    private static func removeNotification(_ morningID: UUID) {
        let center = UNUserNotificationCenter.current()
        center.removePendingNotificationRequests(withIdentifiers: [notificationID(morningID)])
        center.removeDeliveredNotifications(withIdentifiers: [notificationID(morningID)])
    }
}
