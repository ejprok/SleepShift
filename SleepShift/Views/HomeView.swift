import SwiftUI
import SwiftData

/// One focus: your next alarm. A check-in prompt when one is due, and a quiet progress line.
struct HomeView: View {
    var manager: SleepShiftManager
    var onShowHistory: () -> Void
    var onStartOver: () -> Void

    @Query(sort: \WakeAttempt.scheduledTime, order: .reverse) private var attempts: [WakeAttempt]
    @Environment(\.scenePhase) private var scenePhase
    @State private var checkInMorning: QueuedAlarm?
    @State private var showSettings = false
    @State private var retrying = false
    #if DEBUG
    @State private var showDevSettings = false
    #endif

    private var programAttempts: [WakeAttempt] {
        guard let program = manager.activeProgram else { return [] }
        return attempts.filter { $0.program?.persistentModelID == program.persistentModelID }
    }

    var body: some View {
        ScrollView {
            VStack(spacing: 28) {
                if let program = manager.activeProgram {
                    if let pending = manager.pendingCheckIn { checkInPrompt(pending) }
                    hero(program)
                    if let problem = alarmProblem, !program.isPaused { problemBanner(problem) }
                    journey(program)
                    if !program.isPaused { nextFew }
                } else {
                    ContentUnavailableView {
                        Label("No active shift", systemImage: "sunrise")
                    } actions: {
                        PrimaryButton("Set up a shift", action: onStartOver).frame(maxWidth: 260)
                    }
                    .padding(.top, 120)
                }
            }
            .padding(.horizontal, 24).padding(.bottom, 32)
        }
        .background(ShiftStyle.dawn.ignoresSafeArea())
        .background(ShiftStyle.background.ignoresSafeArea())
        .tint(ShiftStyle.accent)
        .toolbar {
            ToolbarItem(placement: .topBarTrailing) {
                Button("History", systemImage: "clock.arrow.circlepath", action: onShowHistory)
            }
            ToolbarItem(placement: .topBarTrailing) {
                Button("Settings", systemImage: "gearshape") { showSettings = true }
            }
            #if DEBUG
            ToolbarItem(placement: .topBarLeading) {
                Button("Developer settings", systemImage: "hammer") { showDevSettings = true }
            }
            #endif
        }
        .task { await manager.observeAlarms() }
        .task { await manager.refresh() }
        .onChange(of: scenePhase) { _, phase in
            if phase == .active { Task { await manager.refresh() } }
        }
        .onChange(of: manager.checkInRequested, initial: true) { _, requested in
            guard requested else { return }
            manager.checkInRequested = false
            checkInMorning = manager.pendingCheckIn
        }
        .sheet(item: $checkInMorning) { morning in
            CheckInView(manager: manager, morning: morning)
        }
        .sheet(isPresented: $showSettings) {
            SettingsView(manager: manager, onStartOver: {
                showSettings = false
                onStartOver()
            })
        }
        #if DEBUG
        .sheet(isPresented: $showDevSettings) { DevSettingsView(manager: manager) }
        #endif
    }

    private var alarmProblem: String? {
        manager.alarmAccess == .denied
            ? "Alarms are off for SleepShift, so nothing will ring."
            : manager.lastScheduleError
    }

    // MARK: - Sections

    private func checkInPrompt(_ morning: QueuedAlarm) -> some View {
        Button { checkInMorning = morning } label: {
            HStack(spacing: 14) {
                Image(systemName: "sun.horizon.fill").font(.title2).foregroundStyle(ShiftStyle.accent)
                VStack(alignment: .leading, spacing: 2) {
                    Text("How did this morning go?").font(.headline).foregroundStyle(.primary)
                    Text("Tap to check in").font(.subheadline).foregroundStyle(.secondary)
                }
                Spacer()
                Image(systemName: "chevron.right").font(.subheadline.weight(.semibold)).foregroundStyle(.tertiary)
            }
            .padding(18)
            .glassEffect(.regular.tint(ShiftStyle.accent.opacity(0.18)).interactive(), in: .rect(cornerRadius: 24))
        }
        .buttonStyle(.plain)
        .accessibilityIdentifier("home.checkIn")
        .padding(.top, 8)
    }

    private func hero(_ program: ShiftProgram) -> some View {
        let next = manager.upcoming.first
        return VStack(spacing: 6) {
            if program.isPaused {
                Text("Paused").font(.title3.weight(.medium)).foregroundStyle(.secondary)
                Text("Your alarms are off.").font(.title2.weight(.semibold))
                PrimaryButton("Resume") { Task { await manager.setPaused(false) } }
                    .frame(maxWidth: 220).padding(.top, 16)
            } else if let next {
                Text(relativeDay(next.date)).font(.title3.weight(.medium)).foregroundStyle(.secondary)
                Text(next.date, style: .time)
                    .font(.system(size: 76, weight: .semibold, design: .rounded))
                    .monospacedDigit()
                    .minimumScaleFactor(0.6).lineLimit(1)
                    .accessibilityLabel("Next alarm \(relativeDay(next.date)) at \(next.date.formatted(date: .omitted, time: .shortened))")
                let bedtime = next.date.addingTimeInterval(-Double(program.plan.sleepMinutes * 60))
                HStack(spacing: 16) {
                    Label("Bed by \(bedtime.formatted(date: .omitted, time: .shortened))", systemImage: "moon.stars")
                    if manager.isNextAlarmConfirmed {
                        Label("Alarm set", systemImage: "checkmark.circle.fill")
                            .foregroundStyle(ShiftStyle.accent)
                    }
                }
                .font(.subheadline).foregroundStyle(.secondary)
            } else {
                Text("No alarm set yet").font(.title2.weight(.semibold))
            }
        }
        .frame(maxWidth: .infinity)
        .padding(.top, manager.pendingCheckIn == nil ? 48 : 16)
    }

    private func problemBanner(_ message: String) -> some View {
        VStack(spacing: 12) {
            Label(message, systemImage: "exclamationmark.triangle.fill")
                .font(.subheadline)
                .frame(maxWidth: .infinity, alignment: .leading)
            if manager.alarmAccess == .denied {
                PrimaryButton("Turn on alarms") {
                    if let url = URL(string: UIApplication.openSettingsURLString) { UIApplication.shared.open(url) }
                }
            } else {
                PrimaryButton("Try again", isBusy: retrying) {
                    retrying = true
                    Task { await manager.requestPermissions(); await manager.rebuildSchedule(); retrying = false }
                }
            }
        }
        .padding(18)
        .background(ShiftStyle.surface, in: RoundedRectangle(cornerRadius: 24, style: .continuous))
    }

    private func journey(_ program: ShiftProgram) -> some View {
        let plan = program.plan
        let done = program.completedAt != nil
        let progress = done ? 1 : Double(program.currentStep - 1) / Double(max(1, program.totalDays))
        let streak = manager.currentStreak(attempts: programAttempts)
        return VStack(spacing: 12) {
            HStack {
                Text(done ? "Goal reached" : "Day \(program.currentStep) of \(program.totalDays)")
                    .font(.headline)
                Spacer()
                if streak > 0 {
                    Label("\(streak)", systemImage: "flame.fill")
                        .font(.subheadline.weight(.semibold)).foregroundStyle(ShiftStyle.accent)
                        .accessibilityLabel("\(streak) day streak")
                }
            }
            ProgressView(value: progress).tint(ShiftStyle.accent)
            HStack {
                Text(ShiftPlan.displayDate(plan.startMinute), style: .time)
                Spacer()
                Text(ShiftPlan.displayDate(plan.targetMinute), style: .time).fontWeight(.semibold)
            }
            .font(.subheadline).foregroundStyle(.secondary).monospacedDigit()
        }
        .padding(20)
        .background(ShiftStyle.surface, in: RoundedRectangle(cornerRadius: 24, style: .continuous))
    }

    @ViewBuilder private var nextFew: some View {
        let later = Array(manager.upcoming.dropFirst().prefix(3))
        if !later.isEmpty {
            VStack(alignment: .leading, spacing: 0) {
                Text("After that").font(.footnote.weight(.semibold)).foregroundStyle(.secondary)
                    .textCase(.uppercase).padding(.bottom, 6)
                ForEach(later) { item in
                    HStack {
                        Text(item.date, format: .dateTime.weekday(.wide))
                        Spacer()
                        Text(item.date, style: .time).monospacedDigit()
                    }
                    .font(.body).foregroundStyle(.secondary)
                    .padding(.vertical, 8)
                }
            }
            .padding(.horizontal, 4)
        }
    }

    private func relativeDay(_ date: Date) -> String {
        let cal = Calendar.current
        if cal.isDateInToday(date) { return "Today" }
        if cal.isDateInTomorrow(date) { return "Tomorrow" }
        return date.formatted(.dateTime.weekday(.wide))
    }
}
