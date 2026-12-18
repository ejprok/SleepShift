import SwiftData
import Foundation

@Model
class ShiftProgram {
    var startWakeTime: Date
    var targetWakeTime: Date
    /// Earliest day the first alarm may ring.
    var startDate: Date
    /// The step (1-based) the next morning uses. Name kept for store compatibility.
    var currentDay: Int
    var isActive: Bool

    // Goals and preferences (defaults let older stores migrate automatically).
    var stepMinutes: Int = 10
    var sleepHours: Double = 8
    var goalReasonRaw: String = ""
    /// When true the plan only moves forward after a confirmed on-time wake-up.
    var requiresCheckIn: Bool = true
    var windDownReminder: Bool = true
    var isPaused: Bool = false
    var completedAt: Date? = nil
    var consecutiveMisses: Int = 0
    /// How many snoozes each morning allows (0 hides the Snooze button).
    var maxSnoozes: Int = 2
    /// Ask "Still up?" a few minutes after "I'm up", and ring again if there's no answer.
    var wakeCheck: Bool = true
    var gentleSound: Bool = true
    /// Read sleep data from Apple Health to help fill in check-ins.
    var useHealth: Bool = false

    init(startWakeTime: Date, targetWakeTime: Date, startDate: Date = .now) {
        self.startWakeTime = startWakeTime
        self.targetWakeTime = targetWakeTime
        self.startDate = startDate
        self.currentDay = 1
        self.isActive = false
    }

    var currentStep: Int {
        get { min(max(currentDay, 1), totalDays) }
        set { currentDay = min(max(newValue, 1), totalDays) }
    }

    var plan: ShiftPlan {
        ShiftPlan(startMinute: ShiftPlan.minute(of: startWakeTime),
                  targetMinute: ShiftPlan.minute(of: targetWakeTime),
                  stepMinutes: stepMinutes,
                  sleepMinutes: Int(sleepHours * 60))
    }

    var totalDays: Int { plan.totalSteps }

    var goalReason: GoalReason? { GoalReason(rawValue: goalReasonRaw) }

    /// True once the current step is the target itself.
    var isAtTarget: Bool { currentStep >= totalDays }
}
