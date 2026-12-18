import SwiftData
import Foundation

enum WakeOutcome: String, CaseIterable, Identifiable {
    case onTime, late, missed, rest, noResponse
    var id: String { rawValue }

    var title: String {
        switch self {
        case .onTime: "Up on time"
        case .late: "Up, but late"
        case .missed: "Slept through"
        case .rest: "Rest day"
        case .noResponse: "No check-in"
        }
    }

    var icon: String {
        switch self {
        case .onTime: "sun.max.fill"
        case .late: "sun.haze"
        case .missed: "moon.zzz"
        case .rest: "cup.and.saucer"
        case .noResponse: "questionmark.circle"
        }
    }

    var countsAsSuccess: Bool { self == .onTime }
}

@Model
class WakeAttempt {
    var day: Int
    var scheduledTime: Date
    var dismissedTime: Date?
    var successful: Bool
    @Relationship(deleteRule: .nullify) var program: ShiftProgram?

    var outcomeRaw: String = ""
    /// 1 (groggy) ... 5 (great); 0 when not answered.
    var restedScore: Int = 0
    var snoozeCount: Int = 0
    var checkedInAt: Date? = nil

    init(day: Int, scheduledTime: Date, program: ShiftProgram?) {
        self.day = day
        self.scheduledTime = scheduledTime
        self.dismissedTime = nil
        self.successful = false
        self.program = program
    }

    var outcome: WakeOutcome {
        if let o = WakeOutcome(rawValue: outcomeRaw) { return o }
        // Records written before outcomes existed.
        return successful ? .onTime : (dismissedTime == nil ? .missed : .late)
    }
}

enum RestedScale {
    static let labels = ["Groggy", "Tired", "Okay", "Good", "Great"]
    static func label(_ score: Int) -> String? {
        (1...5).contains(score) ? labels[score - 1] : nil
    }
}
