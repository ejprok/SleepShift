import Foundation

/// A queued SleepShift alarm, persisted so the app knows which mornings it scheduled
/// and which ones still need a check-in.
struct QueuedAlarm: Codable, Hashable, Identifiable {
    let id: UUID
    let date: Date
    let step: Int
}

/// What happened while an alarm was ringing (recorded by the alarm's buttons,
/// which can run while the app is in the background).
struct AlarmActivity: Codable, Hashable {
    var stoppedAt: Date?
    var snoozeCount: Int = 0
}

/// Small UserDefaults-backed store shared by the app and the alarm button intents.
enum AlarmLog {
    private static let defaults = UserDefaults.standard
    private static let queueKey = "sleepshift.queue"
    private static let activityKey = "sleepshift.activity"
    private static let snoozeParentKey = "sleepshift.snoozeParents"

    static var queue: [QueuedAlarm] {
        get { decode([QueuedAlarm].self, queueKey) ?? [] }
        set { encode(newValue.sorted { $0.date < $1.date }, queueKey) }
    }

    static var activity: [UUID: AlarmActivity] {
        get { decode([UUID: AlarmActivity].self, activityKey) ?? [:] }
        set { encode(newValue, activityKey) }
    }

    /// Snooze alarms get their own IDs; map them back to the morning they belong to.
    static var snoozeParents: [UUID: UUID] {
        get { decode([UUID: UUID].self, snoozeParentKey) ?? [:] }
        set { encode(newValue, snoozeParentKey) }
    }

    static func morningID(for alarmID: UUID) -> UUID {
        snoozeParents[alarmID] ?? alarmID
    }

    static func recordStop(alarmID: UUID, at date: Date = .now) {
        let id = morningID(for: alarmID)
        var all = activity
        var entry = all[id] ?? AlarmActivity()
        if entry.stoppedAt == nil { entry.stoppedAt = date }
        all[id] = entry
        activity = all
    }

    static func recordSnooze(alarmID: UUID, snoozeAlarmID: UUID) {
        let id = morningID(for: alarmID)
        var all = activity
        var entry = all[id] ?? AlarmActivity()
        entry.snoozeCount += 1
        all[id] = entry
        activity = all
        var parents = snoozeParents
        parents[snoozeAlarmID] = id
        snoozeParents = parents
    }

    /// Forget everything about a morning once it has been checked in.
    static func close(morningID: UUID) {
        queue.removeAll { $0.id == morningID }
        var all = activity
        all[morningID] = nil
        activity = all
        snoozeParents = snoozeParents.filter { $0.value != morningID }
    }

    static func reset() {
        defaults.removeObject(forKey: queueKey)
        defaults.removeObject(forKey: activityKey)
        defaults.removeObject(forKey: snoozeParentKey)
    }

    private static func decode<T: Decodable>(_ type: T.Type, _ key: String) -> T? {
        guard let data = defaults.data(forKey: key) else { return nil }
        return try? JSONDecoder().decode(type, from: data)
    }

    private static func encode<T: Encodable>(_ value: T, _ key: String) {
        defaults.set(try? JSONEncoder().encode(value), forKey: key)
    }
}
