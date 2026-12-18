import AppIntents
import AlarmKit
import Foundation

/// Runs when "I'm up" is tapped on the ringing alarm. Records the time so the
/// morning check-in can tell whether you got up on time.
struct StopAlarmIntent: LiveActivityIntent {
    static let title: LocalizedStringResource = "I'm Up"
    static let isDiscoverable = false

    @Parameter(title: "Alarm ID") var alarmID: String

    init() {}
    init(alarmID: String) { self.alarmID = alarmID }

    func perform() async throws -> some IntentResult {
        if let id = UUID(uuidString: alarmID) {
            AlarmLog.recordStop(alarmID: id)
            try? AlarmManager.shared.stop(id: id)
        }
        return .result()
    }
}

/// Runs when "Snooze" is tapped: stops this ring and schedules another a few minutes later.
struct SnoozeAlarmIntent: LiveActivityIntent {
    static let title: LocalizedStringResource = "Snooze"
    static let isDiscoverable = false

    @Parameter(title: "Alarm ID") var alarmID: String

    init() {}
    init(alarmID: String) { self.alarmID = alarmID }

    func perform() async throws -> some IntentResult {
        guard let id = UUID(uuidString: alarmID) else { return .result() }
        try? AlarmManager.shared.stop(id: id)
        let snoozeID = UUID()
        AlarmLog.recordSnooze(alarmID: id, snoozeAlarmID: snoozeID)
        let fireDate = Date.now.addingTimeInterval(Double(AlarmFactory.snoozeMinutes * 60))
        let config = AlarmFactory.configuration(id: snoozeID, date: fireDate, title: "Snoozed — time to get up")
        _ = try? await AlarmManager.shared.schedule(id: snoozeID, configuration: config)
        return .result()
    }
}
