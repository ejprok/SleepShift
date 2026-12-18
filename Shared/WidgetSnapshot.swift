import Foundation

/// What the widgets need to know, written by the app into the shared App Group
/// whenever the alarm queue or check-in state changes.
nonisolated struct WidgetSnapshot: Codable, Sendable, Equatable {
    var hasProgram: Bool
    var isPaused: Bool
    var isComplete: Bool
    var step: Int
    var totalSteps: Int
    var goalMinute: Int
    var sleepMinutes: Int
    /// Future alarm times, earliest first.
    var upcoming: [Date]
    /// The alarm that has rung and still needs a check-in, if any.
    var checkInDue: Date?

    static let appGroup = "group.com.prokopik.SleepShift"
    static let checkInURL = URL(string: "sleepshift://checkin")!
    static let homeURL = URL(string: "sleepshift://home")!
    /// How long after an alarm the widget keeps offering a check-in.
    static let checkInWindow: TimeInterval = 18 * 3600
    private static let key = "widget.snapshot"

    static let empty = WidgetSnapshot(hasProgram: false, isPaused: false, isComplete: false, step: 0, totalSteps: 0,
                                      goalMinute: 360, sleepMinutes: 480, upcoming: [], checkInDue: nil)

    static func load() -> WidgetSnapshot {
        guard let data = UserDefaults(suiteName: appGroup)?.data(forKey: key),
              let snapshot = try? JSONDecoder().decode(WidgetSnapshot.self, from: data) else { return .empty }
        return snapshot
    }

    func save() {
        UserDefaults(suiteName: WidgetSnapshot.appGroup)?.set(try? JSONEncoder().encode(self), forKey: WidgetSnapshot.key)
    }

    // MARK: - State at a moment in time (alarms keep ringing after the app last wrote this)

    /// The alarm that needs a check-in at `date`: either one the app already knows about,
    /// or a queued alarm that has gone off since.
    func checkInDue(at date: Date) -> Date? {
        let candidates = ([checkInDue].compactMap { $0 } + upcoming.filter { $0 <= date })
            .filter { date.timeIntervalSince($0) < WidgetSnapshot.checkInWindow }
        return candidates.max()
    }

    func nextAlarm(after date: Date) -> Date? {
        upcoming.first { $0 > date }
    }

    func bedtime(before alarm: Date) -> Date {
        alarm.addingTimeInterval(-Double(sleepMinutes * 60))
    }

    /// Short progress label, e.g. "Day 2 of 9".
    var stepText: String {
        isComplete ? "At your goal" : "Day \(step) of \(totalSteps)"
    }
}
