import Foundation

/// Pure, testable math for a wake-time shift: which time each step lands on,
/// when the upcoming mornings fall, and what bedtime supports each one.
struct ShiftPlan: Equatable {
    /// Minutes after midnight, 0..<1440.
    let startMinute: Int
    let targetMinute: Int
    let stepMinutes: Int
    let sleepMinutes: Int

    static let minutesPerDay = 1440

    init(startMinute: Int, targetMinute: Int, stepMinutes: Int, sleepMinutes: Int = 480) {
        self.startMinute = ShiftPlan.normalize(startMinute)
        self.targetMinute = ShiftPlan.normalize(targetMinute)
        self.stepMinutes = max(1, stepMinutes)
        self.sleepMinutes = sleepMinutes
    }

    /// Shortest signed distance from start to target, in (-720, 720].
    /// Negative means the target is earlier than the usual wake time.
    var delta: Int {
        var d = targetMinute - startMinute
        if d > 720 { d -= ShiftPlan.minutesPerDay }
        if d <= -720 { d += ShiftPlan.minutesPerDay }
        return d
    }

    var isEarlier: Bool { delta < 0 }

    /// Number of steps to reach the target. Step 1 is the first morning of the shift.
    var totalSteps: Int {
        guard delta != 0 else { return 1 }
        return Int((Double(abs(delta)) / Double(stepMinutes)).rounded(.up))
    }

    /// Unwrapped offset (may be negative or past midnight) from the usual wake time for a step.
    func offset(forStep step: Int) -> Int {
        let s = min(max(step, 1), totalSteps)
        let magnitude = min(s * stepMinutes, abs(delta))
        return delta < 0 ? -magnitude : magnitude
    }

    func wakeMinute(forStep step: Int) -> Int {
        ShiftPlan.normalize(startMinute + offset(forStep: step))
    }

    func bedtimeMinute(forStep step: Int) -> Int {
        ShiftPlan.normalize(wakeMinute(forStep: step) - sleepMinutes)
    }

    /// The upcoming mornings starting from the first wake time after `now`.
    /// - Parameters:
    ///   - currentStep: the step the next morning should use.
    ///   - holdStep: when true every queued morning stays on `currentStep`
    ///     (progress waits for a check-in); when false the plan keeps moving one step per day.
    ///   - notBefore: the earliest calendar day the shift may begin on.
    func upcomingMornings(from now: Date, currentStep: Int, count: Int, holdStep: Bool,
                          notBefore: Date? = nil, calendar: Calendar = .current) -> [Morning] {
        guard count > 0 else { return [] }
        let first = nextOccurrence(of: wakeMinute(forStep: currentStep), after: now,
                                   notBefore: notBefore, calendar: calendar)
        let baseOffset = offset(forStep: currentStep)
        return (0..<count).map { i in
            let step = holdStep ? currentStep : min(currentStep + i, totalSteps)
            let dayShifted = calendar.date(byAdding: .day, value: i, to: first) ?? first
            let date = dayShifted.addingTimeInterval(Double(offset(forStep: step) - baseOffset) * 60)
            return Morning(date: date, step: step)
        }
    }

    /// Earliest date the target is reached, assuming one confirmed step every morning.
    func estimatedFinish(from now: Date, currentStep: Int, calendar: Calendar = .current) -> Date {
        let remaining = max(0, totalSteps - currentStep)
        let mornings = upcomingMornings(from: now, currentStep: currentStep, count: remaining + 1,
                                        holdStep: false, calendar: calendar)
        return mornings.last?.date ?? now
    }

    func nextOccurrence(of minute: Int, after now: Date, notBefore: Date? = nil,
                        calendar: Calendar = .current) -> Date {
        var day = calendar.startOfDay(for: now)
        if let notBefore { day = max(day, calendar.startOfDay(for: notBefore)) }
        for _ in 0..<3 {
            let candidate = ShiftPlan.date(minute: minute, on: day, calendar: calendar)
            if candidate > now { return candidate }
            day = calendar.date(byAdding: .day, value: 1, to: day) ?? day
        }
        return ShiftPlan.date(minute: minute, on: day, calendar: calendar)
    }

    /// A plan whose first step lands exactly on `currentMinute`, used when changing goals mid-shift.
    static func rebased(currentMinute: Int, targetMinute: Int, stepMinutes: Int, sleepMinutes: Int = 480) -> ShiftPlan {
        let direction = ShiftPlan(startMinute: currentMinute, targetMinute: targetMinute, stepMinutes: stepMinutes).delta
        let start = direction == 0 ? currentMinute : currentMinute + (direction < 0 ? stepMinutes : -stepMinutes)
        return ShiftPlan(startMinute: start, targetMinute: targetMinute, stepMinutes: stepMinutes, sleepMinutes: sleepMinutes)
    }

    // MARK: - Helpers

    static func normalize(_ minute: Int) -> Int {
        ((minute % minutesPerDay) + minutesPerDay) % minutesPerDay
    }

    static func minute(of date: Date, calendar: Calendar = .current) -> Int {
        let c = calendar.dateComponents([.hour, .minute], from: date)
        return (c.hour ?? 0) * 60 + (c.minute ?? 0)
    }

    static func date(minute: Int, on day: Date, calendar: Calendar = .current) -> Date {
        let m = normalize(minute)
        return calendar.date(bySettingHour: m / 60, minute: m % 60, second: 0, of: day) ?? day
    }

    /// A Date today at the given minute, for showing a clock time.
    static func displayDate(_ minute: Int) -> Date {
        date(minute: minute, on: .now)
    }

    static func durationText(_ minutes: Int) -> String {
        let h = abs(minutes) / 60, m = abs(minutes) % 60
        switch (h, m) {
        case (0, _): return "\(m) min"
        case (_, 0): return h == 1 ? "1 hour" : "\(h) hours"
        default: return "\(h) hr \(m) min"
        }
    }
}

struct Morning: Codable, Hashable {
    let date: Date
    let step: Int
}

enum ShiftPace: Int, CaseIterable, Identifiable {
    case gentle = 5, steady = 10, quick = 15
    var id: Int { rawValue }
    var title: String {
        switch self {
        case .gentle: "Gentle"
        case .steady: "Steady"
        case .quick: "Quick"
        }
    }
    var detail: String {
        switch self {
        case .gentle: "5 min a day. Barely noticeable."
        case .steady: "10 min a day. What most people pick."
        case .quick: "15 min a day. Faster, but tougher."
        }
    }
}

enum GoalReason: String, CaseIterable, Identifiable {
    case work, exercise, meTime, family, routine, other
    var id: String { rawValue }
    var title: String {
        switch self {
        case .work: "Work or school"
        case .exercise: "Time to exercise"
        case .meTime: "A calm morning to myself"
        case .family: "Family schedule"
        case .routine: "A steadier sleep routine"
        case .other: "Something else"
        }
    }
    var icon: String {
        switch self {
        case .work: "briefcase"
        case .exercise: "figure.run"
        case .meTime: "cup.and.saucer"
        case .family: "figure.2.and.child.holdinghands"
        case .routine: "bed.double"
        case .other: "sparkles"
        }
    }
}
