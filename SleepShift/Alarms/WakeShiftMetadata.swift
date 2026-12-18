import ActivityKit
import AlarmKit
import SwiftUI

// nonisolated required: SWIFT_DEFAULT_ACTOR_ISOLATION = MainActor would otherwise
// prevent conformance to AlarmMetadata, which expects non-isolated access.
nonisolated struct WakeShiftMetadata: AlarmMetadata {}

/// Builds the system alarm SleepShift schedules: "I'm up" stops it and records the time,
/// "Snooze" re-rings in a few minutes.
enum AlarmFactory {
    static let snoozeMinutes = 9
    static let tint = Color(red: 0.45, green: 0.48, blue: 0.95)
    /// Soft chimes that build in volume; bundled in Sounds/.
    static let gentleSoundName = "SleepShiftGentle.caf"

    /// - Parameter allowSnooze: false leaves only "I'm up" on the alarm (used once snoozes run out).
    static func configuration(id: UUID, date: Date, title: String, allowSnooze: Bool = AlarmPrefs.maxSnoozes > 0) -> AlarmManager.AlarmConfiguration<WakeShiftMetadata> {
        let alert = AlarmPresentation.Alert(
            title: LocalizedStringResource(stringLiteral: title),
            stopButton: AlarmButton(text: "I'm up", textColor: .white, systemImageName: "sun.max.fill"),
            secondaryButton: allowSnooze ? AlarmButton(text: "Snooze", textColor: .white, systemImageName: "zzz") : nil,
            secondaryButtonBehavior: allowSnooze ? .custom : nil
        )
        let attributes = AlarmAttributes<WakeShiftMetadata>(
            presentation: AlarmPresentation(alert: alert),
            tintColor: tint
        )
        return AlarmManager.AlarmConfiguration<WakeShiftMetadata>(
            schedule: .fixed(date),
            attributes: attributes,
            stopIntent: StopAlarmIntent(alarmID: id.uuidString),
            secondaryIntent: allowSnooze ? SnoozeAlarmIntent(alarmID: id.uuidString) : nil,
            sound: AlarmPrefs.gentleSound ? .named(gentleSoundName) : .default
        )
    }
}
