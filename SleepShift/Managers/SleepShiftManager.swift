import Foundation
import SwiftData
import SwiftUI
import AlarmKit
import WidgetKit

/// Everything the user chose during onboarding.
struct GoalDraft {
    var usualWake: Date
    var targetWake: Date
    var sleepHours: Double
    var pace: ShiftPace
    var reason: GoalReason?
    var requiresCheckIn: Bool
    var windDownReminder: Bool
    var maxSnoozes: Int = 2
    var wakeCheck: Bool = true
    var gentleSound: Bool = true
    var useHealth: Bool = false
}

enum AlarmAccess { case unknown, allowed, denied }

@MainActor @Observable
final class SleepShiftManager {
    static let shared = SleepShiftManager()

    /// How many mornings of alarms are kept queued with the system.
    static let queueLength = 7
    /// Getting up within this many minutes of the alarm counts as on time.
    static let onTimeWindowMinutes = 15
    /// Mornings older than this without a check-in are closed automatically.
    static let checkInExpiryHours = 18.0

    var activeProgram: ShiftProgram?
    var alarmAccess: AlarmAccess = .unknown
    var lastScheduleError: String?
    /// Mornings scheduled ahead (alarm time still in the future).
    private(set) var upcoming: [QueuedAlarm] = []
    /// The most recent morning whose alarm has rung but has no check-in yet.
    private(set) var pendingCheckIn: QueuedAlarm?
    /// Set when the user opens the app from a check-in notification.
    var checkInRequested = false
    /// Increments whenever history changes so views can refresh derived data.
    private(set) var historyVersion = 0
    /// IDs of SleepShift alarms iOS reports as actually scheduled (not just what we asked for).
    private(set) var systemAlarmIDs: Set<UUID> = []

    /// True when iOS confirms the next queued alarm exists.
    var isNextAlarmConfirmed: Bool {
        guard let next = upcoming.first else { return false }
        return systemAlarmIDs.contains(next.id)
    }

    private var modelContext: ModelContext?
    private let alarmManager = AlarmManager.shared

    // MARK: - Dev Mode
    var isDevMode: Bool = UserDefaults.standard.bool(forKey: "sleepshift.devMode") {
        didSet { UserDefaults.standard.set(isDevMode, forKey: "sleepshift.devMode") }
    }
    /// Minutes between queued alarms in dev mode.
    var devModeIntervalMinutes: Int = max(1, UserDefaults.standard.integer(forKey: "sleepshift.devInterval") == 0
        ? 5 : UserDefaults.standard.integer(forKey: "sleepshift.devInterval")) {
        didSet { UserDefaults.standard.set(devModeIntervalMinutes, forKey: "sleepshift.devInterval") }
    }

    private init() {}

    func setup(context: ModelContext) {
        modelContext = context
        loadActiveProgram()
        syncFromLog()
        refreshAuthorization()
    }

    private func loadActiveProgram() {
        let descriptor = FetchDescriptor<ShiftProgram>(predicate: #Predicate { $0.isActive })
        activeProgram = try? modelContext?.fetch(descriptor).first
    }

    // MARK: - Program lifecycle

    func startProgram(_ result: GoalDraft) async {
        guard let context = modelContext else { return }
        endProgram()

        let program = ShiftProgram(startWakeTime: result.usualWake, targetWakeTime: result.targetWake)
        program.stepMinutes = result.pace.rawValue
        program.sleepHours = result.sleepHours
        program.goalReasonRaw = result.reason?.rawValue ?? ""
        program.requiresCheckIn = result.requiresCheckIn
        program.windDownReminder = result.windDownReminder
        program.applyAlarmPrefs(result)
        program.isActive = true
        context.insert(program)
        try? context.save()
        activeProgram = program

        await requestPermissions()
        await rebuildSchedule()
    }

    /// Cancels every alarm and deactivates the current program.
    func endProgram() {
        cancelAllAlarms()
        Task { await ReminderScheduler.clearAll() }
        if let program = activeProgram {
            program.isActive = false
            try? modelContext?.save()
        }
        activeProgram = nil
        AlarmLog.reset()
        syncFromLog()
    }

    func setPaused(_ paused: Bool) async {
        guard let program = activeProgram else { return }
        program.isPaused = paused
        try? modelContext?.save()
        await rebuildSchedule()
    }

    /// The wake time the next morning uses right now.
    var currentWakeMinute: Int? {
        activeProgram.map { $0.plan.wakeMinute(forStep: $0.currentStep) }
    }

    /// Applies edited goals and preferences. `draft.usualWake` is the wake time to continue from
    /// (today's step unless the user corrected it); a new goal, pace or starting time restarts
    /// the plan from there, so the next alarm lands on that time and steps continue.
    func updateGoals(_ draft: GoalDraft) async {
        guard let program = activeProgram, let current = currentWakeMinute else { return }
        let targetChanged = ShiftPlan.minute(of: draft.targetWake) != ShiftPlan.minute(of: program.targetWakeTime)
        let paceChanged = draft.pace.rawValue != program.stepMinutes
        let nowMinute = ShiftPlan.minute(of: draft.usualWake)
        let currentChanged = nowMinute != current
        if targetChanged || paceChanged || currentChanged {
            let rebased = ShiftPlan.rebased(currentMinute: nowMinute, targetMinute: ShiftPlan.minute(of: draft.targetWake),
                                            stepMinutes: draft.pace.rawValue)
            program.startWakeTime = ShiftPlan.displayDate(rebased.startMinute)
            program.targetWakeTime = draft.targetWake
            program.stepMinutes = draft.pace.rawValue
            program.currentStep = 1
            program.consecutiveMisses = 0
            if targetChanged { program.completedAt = nil }
        }
        program.sleepHours = draft.sleepHours
        program.requiresCheckIn = draft.requiresCheckIn
        program.windDownReminder = draft.windDownReminder
        program.applyAlarmPrefs(draft)
        try? modelContext?.save()
        await rebuildSchedule()
    }

    // MARK: - Permissions

    func refreshAuthorization() {
        switch alarmManager.authorizationState {
        case .authorized: alarmAccess = .allowed
        case .denied: alarmAccess = .denied
        default: alarmAccess = .unknown
        }
    }

    func requestPermissions() async {
        if alarmManager.authorizationState == .notDetermined {
            _ = try? await alarmManager.requestAuthorization()
        }
        refreshAuthorization()
        _ = await ReminderScheduler.requestAuthorization()
    }

    // MARK: - Scheduling

    /// Recomputes the next mornings and replaces every queued system alarm and reminder.
    func rebuildSchedule() async {
        guard let program = activeProgram else { return }
        let now = Date.now
        AlarmPrefs.update(from: program)

        // Keep mornings that have already rung (they may still need a check-in); drop the future.
        var queue = AlarmLog.queue
        for item in queue where item.date > now { try? alarmManager.cancel(id: item.id) }
        queue.removeAll { $0.date > now }

        if program.isPaused {
            AlarmLog.queue = queue
            syncFromLog()
            await ReminderScheduler.clearAll()
            return
        }

        let mornings = plannedMornings(for: program, now: now)
        refreshAuthorization()
        if alarmAccess == .unknown { await requestPermissions() }

        var failures = 0
        var lastError: String?
        var newItems: [QueuedAlarm] = []
        for morning in mornings {
            let item = QueuedAlarm(id: UUID(), date: morning.date, step: morning.step)
            newItems.append(item)
            guard alarmAccess == .allowed else { continue }
            let title = alarmTitle(for: item, program: program)
            do {
                _ = try await alarmManager.schedule(id: item.id, configuration: AlarmFactory.configuration(id: item.id, date: item.date, title: title))
            } catch {
                failures += 1
                lastError = error.localizedDescription
            }
        }

        switch (alarmAccess, failures) {
        case (.denied, _): lastScheduleError = "Alarms are turned off for SleepShift. Turn them on in Settings so your wake-ups can ring."
        case (.unknown, _): lastScheduleError = "SleepShift needs permission to set alarms."
        case (_, 0): lastScheduleError = nil
        default: lastScheduleError = "Couldn't set \(failures) of \(mornings.count) alarms. \(lastError ?? "")"
        }

        AlarmLog.queue = queue + newItems
        syncFromLog()
        await ReminderScheduler.reschedule(mornings: newItems, plan: program.plan, windDown: program.windDownReminder)
    }

    private func plannedMornings(for program: ShiftProgram, now: Date) -> [Morning] {
        let plan = program.plan
        let count = SleepShiftManager.queueLength
        if isDevMode {
            // Compressed timing for testing: the same sequence, minutes apart.
            return (0..<count).map { i in
                let step = program.requiresCheckIn ? program.currentStep : min(program.currentStep + i, plan.totalSteps)
                return Morning(date: now.addingTimeInterval(Double((i + 1) * devModeIntervalMinutes * 60)), step: step)
            }
        }
        return plan.upcomingMornings(from: now, currentStep: program.currentStep, count: count,
                                     holdStep: program.requiresCheckIn, notBefore: program.startDate)
    }

    private func alarmTitle(for item: QueuedAlarm, program: ShiftProgram) -> String {
        if program.isAtTarget && item.step >= program.totalDays { return "Good morning, you're at your goal time" }
        return "Good morning · Step \(item.step) of \(program.totalDays)"
    }

    private func cancelAllAlarms() {
        for item in AlarmLog.queue { try? alarmManager.cancel(id: item.id) }
        for id in AlarmLog.snoozeParents.keys { try? alarmManager.cancel(id: id) }
    }

    /// Called whenever the app comes to the foreground or refreshes in the background.
    func refresh() async {
        refreshAuthorization()
        guard let program = activeProgram else { return }
        let now = Date.now

        // Close out stale mornings nobody checked in for.
        let past = AlarmLog.queue.filter { $0.date <= now }.sorted { $0.date < $1.date }
        for (index, item) in past.enumerated() {
            let isLatest = index == past.count - 1
            let expired = now.timeIntervalSince(item.date) > SleepShiftManager.checkInExpiryHours * 3600
            if !isLatest || expired {
                record(item, outcome: .noResponse, rested: 0, program: program)
            }
        }
        syncFromLog()

        // Top up the queue, or repair it if alarms went missing.
        let systemIDs = Set(((try? alarmManager.alarms) ?? []).map(\.id))
        let missing = alarmAccess == .allowed && upcoming.contains { !systemIDs.contains($0.id) }
        if !program.isPaused && (upcoming.count < SleepShiftManager.queueLength || missing) {
            await rebuildSchedule()
        }
    }

    func observeAlarms() async {
        for await _ in alarmManager.alarmUpdates {
            syncFromLog()
        }
    }

    private func syncFromLog() {
        let now = Date.now
        let queue = AlarmLog.queue
        upcoming = queue.filter { $0.date > now }
        pendingCheckIn = activeProgram == nil ? nil : queue.filter { $0.date <= now }.max { $0.date < $1.date }
        systemAlarmIDs = Set(((try? alarmManager.alarms) ?? []).map(\.id))
        publishWidgetSnapshot()
    }

    /// Hands the widgets what they need and asks them to refresh if anything changed.
    private func publishWidgetSnapshot() {
        var snapshot = WidgetSnapshot.empty
        if let program = activeProgram {
            snapshot = WidgetSnapshot(
                hasProgram: true, isPaused: program.isPaused, isComplete: program.completedAt != nil,
                step: upcoming.first?.step ?? program.currentStep, totalSteps: program.totalDays,
                goalMinute: ShiftPlan.minute(of: program.targetWakeTime), sleepMinutes: program.plan.sleepMinutes,
                upcoming: program.isPaused ? [] : upcoming.map(\.date), checkInDue: pendingCheckIn?.date)
        }
        guard snapshot != WidgetSnapshot.load() else { return }
        snapshot.save()
        WidgetCenter.shared.reloadAllTimelines()
    }

    // MARK: - Check-in

    func activity(for morning: QueuedAlarm) -> AlarmActivity {
        AlarmLog.activity[morning.id] ?? AlarmActivity()
    }

    /// A best guess based on when the alarm was stopped, to pre-select in the check-in.
    func suggestedOutcome(for morning: QueuedAlarm, now: Date = .now) -> WakeOutcome {
        let act = activity(for: morning)
        if act.recheckRang == true { return .late }
        if let health = healthWake[morning.id], health.wentBackToSleep { return .late }
        let reference = health(for: morning)?.wokeAt ?? act.stoppedAt ?? now
        let minutesLate = reference.timeIntervalSince(morning.date) / 60
        return minutesLate <= Double(SleepShiftManager.onTimeWindowMinutes) ? .onTime : .late
    }

    /// Apple Health's view of a morning, loaded by `loadHealth(for:)` when the user opted in.
    private(set) var healthWake: [UUID: HealthSleep.Wake] = [:]

    func health(for morning: QueuedAlarm) -> HealthSleep.Wake? { healthWake[morning.id] }

    func loadHealth(for morning: QueuedAlarm) async {
        guard activeProgram?.useHealth == true else { return }
        let act = activity(for: morning)
        if let wake = await HealthSleep.wake(alarm: morning.date, stoppedAt: act.stoppedAt) {
            healthWake[morning.id] = wake
        }
    }

    /// Records the check-in, moves the plan forward (or holds / eases back), and reschedules.
    /// Returns a short message describing what changed.
    @discardableResult
    func checkIn(_ morning: QueuedAlarm, outcome: WakeOutcome, rested: Int) async -> String {
        guard let program = activeProgram else { return "" }
        let before = program.currentStep
        let wasComplete = program.completedAt != nil
        record(morning, outcome: outcome, rested: rested, program: program)
        ReminderScheduler.removeCheckInNudge(for: morning.id)
        await rebuildSchedule()

        let plan = program.plan
        let nextTime = upcoming.first.map { $0.date.formatted(date: .omitted, time: .shortened) } ?? "—"
        switch outcome {
        case .onTime where program.completedAt != nil && !wasComplete:
            return "You did it. You're waking up at your goal time. SleepShift will keep your alarm there."
        case .onTime where program.currentStep > before:
            return "Tomorrow moves \(ShiftPlan.durationText(plan.stepMinutes)) \(plan.isEarlier ? "earlier" : "later"), to \(nextTime)."
        case .onTime:
            return "Nice work. Your alarm stays at \(nextTime)."
        case .missed where program.currentStep < before:
            return "Two tough mornings in a row, so we've eased back a step. Tomorrow's alarm is \(nextTime)."
        case .missed, .late:
            return "No problem. We'll hold here until it feels easy. Tomorrow's alarm is \(nextTime)."
        case .rest:
            return "Enjoy the rest. Your plan picks up again tomorrow at \(nextTime)."
        case .noResponse:
            return ""
        }
    }

    private func record(_ morning: QueuedAlarm, outcome: WakeOutcome, rested: Int, program: ShiftProgram) {
        let act = activity(for: morning)
        if let context = modelContext {
            let attempt = WakeAttempt(day: morning.step, scheduledTime: morning.date, program: program)
            attempt.dismissedTime = act.stoppedAt
            attempt.snoozeCount = act.snoozeCount
            attempt.outcomeRaw = outcome.rawValue
            attempt.successful = outcome.countsAsSuccess
            attempt.restedScore = rested
            attempt.checkedInAt = outcome == .noResponse ? nil : .now
            context.insert(attempt)
        }
        applyProgress(step: morning.step, outcome: outcome, program: program)
        try? modelContext?.save()
        AlarmLog.close(morningID: morning.id)
        historyVersion += 1
    }

    /// The progression rules: advance on a confirmed on-time wake, hold otherwise,
    /// and ease back one step after two missed mornings in a row.
    private func applyProgress(step: Int, outcome: WakeOutcome, program: ShiftProgram) {
        let strict = program.requiresCheckIn
        switch outcome {
        case .onTime:
            program.consecutiveMisses = 0
            if step >= program.totalDays {
                if program.completedAt == nil { program.completedAt = .now }
            }
            program.currentStep = max(program.currentStep, step + 1)
        case .late:
            program.consecutiveMisses = 0
            program.currentStep = strict ? step : max(program.currentStep, step + 1)
        case .noResponse:
            if !strict { program.currentStep = max(program.currentStep, step + 1) }
        case .missed:
            program.consecutiveMisses += 1
            if program.consecutiveMisses >= 2 && step > 1 {
                program.currentStep = step - 1
                program.consecutiveMisses = 0
            } else {
                program.currentStep = step
            }
        case .rest:
            program.currentStep = min(program.currentStep, step)
        }
    }

    // MARK: - Stats

    /// Consecutive on-time mornings, most recent first. Rest days don't break a streak.
    func currentStreak(attempts: [WakeAttempt]) -> Int {
        var streak = 0
        for attempt in attempts.sorted(by: { $0.scheduledTime > $1.scheduledTime }) {
            switch attempt.outcome {
            case .onTime: streak += 1
            case .rest: continue
            default: return streak
            }
        }
        return streak
    }

    // MARK: - Dev helpers

    #if DEBUG
    /// Every alarm iOS has for SleepShift right now, for the developer menu.
    struct SystemAlarmInfo: Identifiable {
        let id: UUID
        let date: Date?
        let state: String
        let isQueued: Bool
    }

    func systemAlarms() -> [SystemAlarmInfo] {
        let queued = Set(AlarmLog.queue.map(\.id))
        let alarms = (try? alarmManager.alarms) ?? []
        return alarms.map { alarm in
            var date: Date?
            if case .fixed(let d) = alarm.schedule { date = d }
            return SystemAlarmInfo(id: alarm.id, date: date, state: "\(alarm.state)", isQueued: queued.contains(alarm.id))
        }
        .sorted { ($0.date ?? .distantFuture) < ($1.date ?? .distantFuture) }
    }

    var authorizationDescription: String { "\(alarmManager.authorizationState)" }

    /// Schedules a one-off alarm (outside the plan) to check that alarms ring on this device.
    func scheduleTestAlarm(in seconds: TimeInterval = 30) async -> String {
        await requestPermissions()
        guard alarmAccess == .allowed else { return "Alarms aren't allowed: \(authorizationDescription)" }
        let id = UUID()
        let date = Date.now.addingTimeInterval(seconds)
        do {
            _ = try await alarmManager.schedule(id: id, configuration: AlarmFactory.configuration(id: id, date: date, title: "SleepShift test alarm"))
            syncFromLog()
            return "Test alarm set for \(date.formatted(date: .omitted, time: .standard)). Lock your phone and wait."
        } catch {
            return "Couldn't schedule: \(error.localizedDescription)"
        }
    }

    /// Pretends the next queued alarm just rang so the check-in flow can be tested.
    func simulateAlarmRang() {
        var queue = AlarmLog.queue
        guard let next = queue.filter({ $0.date > .now }).min(by: { $0.date < $1.date }),
              let index = queue.firstIndex(of: next) else { return }
        try? alarmManager.cancel(id: next.id)
        queue[index] = QueuedAlarm(id: next.id, date: Date.now.addingTimeInterval(-60), step: next.step)
        AlarmLog.queue = queue
        AlarmLog.recordStop(alarmID: next.id)
        syncFromLog()
        // Ask "Still up?" after 10 seconds instead of minutes, so it can be tried right away.
        Task { await WakeCheck.alarmStopped(next.id, askAfter: 10) }
    }
    #endif
}
