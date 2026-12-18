import SwiftUI

/// A one-question-per-screen guided flow, used both for first-time setup and for changing your goal later.
struct GoalFlowView: View {
    enum Mode {
        case onboarding
        /// Editing an active shift; `currentMinute` is the wake time the user is on right now.
        case edit(currentMinute: Int)
    }

    private enum Page: Hashable { case welcome, reason, usual, goal, sleep, pace, waking, checkIns, routine, review }

    let mode: Mode
    let onFinish: (GoalDraft) -> Void
    var onCancel: (() -> Void)? = nil

    @State private var draft: GoalDraft
    @State private var index = 0
    @State private var finishing = false
    @Environment(\.openURL) private var openURL

    init(mode: Mode, draft: GoalDraft = .default, onFinish: @escaping (GoalDraft) -> Void, onCancel: (() -> Void)? = nil) {
        self.mode = mode
        self.onFinish = onFinish
        self.onCancel = onCancel
        _draft = State(initialValue: draft)
    }

    private var isEditing: Bool { if case .edit = mode { true } else { false } }

    private var pages: [Page] {
        isEditing ? [.usual, .goal, .sleep, .pace, .review]
                  : [.welcome, .reason, .usual, .goal, .sleep, .pace, .waking, .checkIns, .routine, .review]
    }
    private var page: Page { pages[index] }

    /// Where the plan starts from: the usual time when onboarding, today's step when editing.
    private var fromMinute: Int { ShiftPlan.minute(of: draft.usualWake) }

    private func plan(_ pace: ShiftPace? = nil) -> ShiftPlan {
        let target = ShiftPlan.minute(of: draft.targetWake)
        let step = (pace ?? draft.pace).rawValue
        let sleep = Int(draft.sleepHours * 60)
        if isEditing {
            return ShiftPlan.rebased(currentMinute: fromMinute, targetMinute: target, stepMinutes: step, sleepMinutes: sleep)
        }
        return ShiftPlan(startMinute: fromMinute, targetMinute: target, stepMinutes: step, sleepMinutes: sleep)
    }

    var body: some View {
        NavigationStack {
            VStack(spacing: 0) {
                ScrollView {
                    content
                        .frame(maxWidth: .infinity, alignment: .leading)
                        .padding(.horizontal, 24).padding(.top, 8)
                        .id(page)
                        .transition(.asymmetric(insertion: .opacity.combined(with: .offset(x: 24)), removal: .opacity))
                }
                .scrollBounceBehavior(.basedOnSize)

                PrimaryButton(buttonTitle, isBusy: finishing) { next() }
                    .disabled(!canContinue)
                    .padding(.horizontal, 24).padding(.bottom, 12)
                    .accessibilityIdentifier("flow.continue")
            }
            .background(ShiftStyle.dawn.ignoresSafeArea())
            .background(ShiftStyle.background.ignoresSafeArea())
            .toolbar { toolbar }
            .navigationBarTitleDisplayMode(.inline)
        }
        .tint(ShiftStyle.accent)
    }

    // MARK: - Navigation

    @ToolbarContentBuilder private var toolbar: some ToolbarContent {
        if index > 0 && !finishing {
            ToolbarItem(placement: .topBarLeading) {
                Button { move(-1) } label: { Image(systemName: "chevron.backward") }
                    .accessibilityLabel("Back")
            }
        }
        if page != .welcome {
            ToolbarItem(placement: .principal) { progressDots }
        }
        if let onCancel {
            ToolbarItem(placement: .topBarTrailing) {
                Button(role: .close, action: onCancel)
            }
        }
    }

    private var progressDots: some View {
        let shown = pages.filter { $0 != .welcome }
        let current = shown.firstIndex(of: page) ?? 0
        return HStack(spacing: 6) {
            ForEach(shown.indices, id: \.self) { i in
                Capsule()
                    .fill(i <= current ? ShiftStyle.accent : Color.secondary.opacity(0.25))
                    .frame(width: i == current ? 18 : 6, height: 6)
            }
        }
        .animation(.snappy, value: current)
        .accessibilityElement()
        .accessibilityLabel("Step \(current + 1) of \(shown.count)")
    }

    private var buttonTitle: String {
        switch page {
        case .welcome: "Get started"
        case .reason: draft.reason == nil ? "Skip" : "Continue"
        case .review: isEditing ? "Use this plan" : "Start"
        default: "Continue"
        }
    }

    private var canContinue: Bool {
        page == .goal ? fromMinute != ShiftPlan.minute(of: draft.targetWake) : true
    }

    private func next() {
        if page == .review {
            finishing = !isEditing
            onFinish(draft)
        } else {
            move(1)
        }
    }

    private func move(_ delta: Int) {
        withAnimation(.snappy) { index = min(max(index + delta, 0), pages.count - 1) }
    }

    // MARK: - Pages

    @ViewBuilder private var content: some View {
        switch page {
        case .welcome: welcome
        case .reason: reasonPage
        case .usual: usualPage
        case .goal: goalPage
        case .sleep: sleepPage
        case .pace: pacePage
        case .waking: wakingPage
        case .checkIns: checkInsPage
        case .routine: routinePage
        case .review: reviewPage
        }
    }

    private var welcome: some View {
        VStack(alignment: .leading, spacing: 20) {
            DawnIllustration().padding(.vertical, 40)
            Text("Shift your mornings, gently.")
                .font(.largeTitle.bold())
            Text("SleepShift moves your alarm a few minutes each day and checks in to see how it went.")
                .font(.title3).foregroundStyle(.secondary)
        }
    }

    private var reasonPage: some View {
        VStack(alignment: .leading, spacing: 28) {
            heading("What's it for?", "A reason makes early alarms easier to keep.")
            VStack(spacing: 10) {
                ForEach(GoalReason.allCases) { r in
                    ChoiceRow(icon: r.icon, title: r.title, isSelected: draft.reason == r) {
                        draft.reason = draft.reason == r ? nil : r
                    }
                }
            }
        }
    }

    private var usualPage: some View {
        VStack(alignment: .leading, spacing: 28) {
            if case .edit(let planned) = mode {
                heading("When do you wake up these days?",
                        "Your plan has you at \(ShiftPlan.displayDate(planned).formatted(date: .omitted, time: .shortened)). Change it if that's not true anymore.")
            } else {
                heading("When do you usually wake up?", "Your real time on most days.")
            }
            wheel($draft.usualWake)
        }
    }

    private var goalPage: some View {
        let p = plan()
        let delta = ShiftPlan(startMinute: fromMinute, targetMinute: p.targetMinute, stepMinutes: 1).delta
        return VStack(alignment: .leading, spacing: 28) {
            if case .edit = mode {
                heading("What's your new goal?", "Starting from \(ShiftPlan.displayDate(fromMinute).formatted(date: .omitted, time: .shortened)).")
            } else {
                heading("When do you want to wake up?", "Earlier or later both work.")
            }
            wheel($draft.targetWake)
            Group {
                if delta == 0 {
                    Text("Pick a different time to make a plan.")
                } else {
                    Text("\(ShiftPlan.durationText(delta)) \(delta < 0 ? "earlier" : "later")")
                        .foregroundStyle(ShiftStyle.accent)
                }
            }
            .font(.headline).frame(maxWidth: .infinity)
            .contentTransition(.numericText())
        }
    }

    private var sleepPage: some View {
        let bedtime = ShiftPlan.displayDate(ShiftPlan.normalize(ShiftPlan.minute(of: draft.targetWake) - Int(draft.sleepHours * 60)))
        return VStack(alignment: .leading, spacing: 28) {
            heading("How much sleep do you need?", "Most adults need 7–9 hours.")
            VStack(spacing: 20) {
                Text(draft.sleepHours.formatted(.number.precision(.fractionLength(0...1))) + " hours")
                    .font(.system(size: 56, weight: .semibold, design: .rounded))
                    .contentTransition(.numericText(value: draft.sleepHours))
                HStack(spacing: 16) {
                    roundButton("minus") { draft.sleepHours = max(5, draft.sleepHours - 0.5) }
                        .disabled(draft.sleepHours <= 5)
                    roundButton("plus") { draft.sleepHours = min(11, draft.sleepHours + 0.5) }
                        .disabled(draft.sleepHours >= 11)
                }
                Label("At your goal, that's bed by \(bedtime.formatted(date: .omitted, time: .shortened))", systemImage: "moon.stars")
                    .font(.subheadline).foregroundStyle(.secondary)
            }
            .frame(maxWidth: .infinity)
            .padding(.top, 12)
            .animation(.snappy, value: draft.sleepHours)
        }
    }

    private var pacePage: some View {
        VStack(alignment: .leading, spacing: 28) {
            heading("How fast should it go?", "Smaller steps are easier to stick with.")
            VStack(spacing: 10) {
                ForEach(ShiftPace.allCases) { option in
                    ChoiceRow(icon: nil, title: option.title,
                              detail: "\(option.rawValue) min a day · \(plan(option).totalSteps) mornings",
                              isSelected: draft.pace == option) { draft.pace = option }
                }
            }
        }
    }

    private var checkInsPage: some View {
        VStack(alignment: .leading, spacing: 28) {
            heading("Morning check-ins", "After each alarm, tap how it went. Your plan adjusts.")
            VStack(spacing: 0) {
                Toggle(isOn: $draft.requiresCheckIn) {
                    toggleLabel("Wait for my check-in", "Only move on after a good morning.")
                }
                .padding(18)
                Divider().padding(.leading, 18)
                Toggle(isOn: $draft.windDownReminder) {
                    toggleLabel("Bedtime reminder", "A nudge 30 min before bed.")
                }
                .padding(18)
            }
            .background(ShiftStyle.surface, in: RoundedRectangle(cornerRadius: 20, style: .continuous))
        }
    }

    private var wakingPage: some View {
        VStack(alignment: .leading, spacing: 28) {
            heading("Waking up", "A few things that make it harder to drift back to sleep.")
            VStack(alignment: .leading, spacing: 12) {
                Text("Snoozes").font(.headline)
                HStack(spacing: 8) {
                    ForEach(0...3, id: \.self) { n in
                        Button { draft.maxSnoozes = n } label: {
                            Text(n == 0 ? "None" : "\(n)")
                                .font(.body.weight(.medium))
                                .frame(maxWidth: .infinity).padding(.vertical, 12)
                                .foregroundStyle(draft.maxSnoozes == n ? ShiftStyle.accent : .primary)
                                .background(draft.maxSnoozes == n ? ShiftStyle.accent.opacity(0.15) : ShiftStyle.surface, in: Capsule())
                        }
                        .buttonStyle(.plain)
                        .accessibilityAddTraits(draft.maxSnoozes == n ? .isSelected : [])
                    }
                }
                Text(draft.maxSnoozes == 0 ? "The alarm only has \"I'm up\"."
                     : "\(AlarmFactory.snoozeMinutes) min each. After the last one, the alarm only has \"I'm up\".")
                    .font(.subheadline).foregroundStyle(.secondary)
            }
            VStack(spacing: 0) {
                Toggle(isOn: $draft.wakeCheck) {
                    toggleLabel("\"Still up?\" check", "\(WakeCheck.askAfterMinutes) min after \"I'm up\", tap to confirm. No answer and the alarm rings again.")
                }
                .padding(18)
                Divider().padding(.leading, 18)
                Toggle(isOn: $draft.gentleSound) {
                    toggleLabel("Gentle sound", "Soft chimes that get louder, instead of the standard alarm.")
                }
                .padding(18)
            }
            .background(ShiftStyle.surface, in: RoundedRectangle(cornerRadius: 20, style: .continuous))
        }
    }

    private var routinePage: some View {
        VStack(alignment: .leading, spacing: 28) {
            heading("Already have a sleep routine?", "SleepShift works alongside what's on your iPhone. A couple of things to check:")
            VStack(alignment: .leading, spacing: 22) {
                routineItem("alarm", "Health wake-up alarm",
                            "If Health's sleep schedule has a wake-up alarm, turn it off. Otherwise two alarms will ring.",
                            button: "Open Health", url: "x-apple-health://")
                routineItem("moon.fill", "Sleep Focus",
                            "Keep it. Set it to end around your goal time once, and you won't need to change it. SleepShift's alarms always ring through Focus. In Settings › Focus › Sleep, allow Time Sensitive notifications so \"Still up?\" gets through.",
                            button: nil, url: nil)
            }
            if HealthSleep.isAvailable {
                Toggle(isOn: Binding(get: { draft.useHealth }, set: { on in
                    draft.useHealth = on
                    if on { Task { await HealthSleep.requestAccess() } }
                })) {
                    toggleLabel("Use Apple Health sleep", "If you track sleep with Apple Watch or iPhone, SleepShift reads when you woke up to fill in check-ins.")
                }
                .padding(18)
                .background(ShiftStyle.surface, in: RoundedRectangle(cornerRadius: 20, style: .continuous))
            }
        }
    }

    private func routineItem(_ icon: String, _ title: String, _ detail: String, button: String?, url: String?) -> some View {
        HStack(alignment: .top, spacing: 14) {
            Image(systemName: icon).font(.title3).foregroundStyle(ShiftStyle.accent).frame(width: 28)
            VStack(alignment: .leading, spacing: 6) {
                Text(title).font(.headline)
                Text(detail).font(.subheadline).foregroundStyle(.secondary)
                if let button, let url, let link = URL(string: url) {
                    Button(button) { openURL(link) }
                        .font(.subheadline.weight(.semibold))
                        .padding(.top, 2)
                }
            }
        }
    }

    private var reviewPage: some View {
        let p = plan()
        let finish = p.estimatedFinish(from: .now, currentStep: 1)
        let firstAlarm = p.upcomingMornings(from: .now, currentStep: 1, count: 1, holdStep: true).first?.date ?? .now
        return VStack(alignment: .leading, spacing: 28) {
            heading(isEditing ? "Your new plan" : "Here's your plan",
                    "\(p.totalSteps) mornings, \(ShiftPlan.durationText(p.stepMinutes)) at a time.")

            PlanTimeline(plan: p, startLabel: relativeDay(firstAlarm).capitalized, finish: finish)

            VStack(alignment: .leading, spacing: 16) {
                fact("alarm", "First alarm \(relativeDay(firstAlarm)) at \(firstAlarm.formatted(date: .omitted, time: .shortened))")
                fact("moon.stars", "Bed by \(ShiftPlan.displayDate(p.bedtimeMinute(forStep: 1)).formatted(date: .omitted, time: .shortened)) for \(draft.sleepHours.formatted(.number.precision(.fractionLength(0...1)))) hours")
                fact("zzz", draft.maxSnoozes == 0 ? "No snoozing" : "Up to \(draft.maxSnoozes) snooze\(draft.maxSnoozes == 1 ? "" : "s")\(draft.wakeCheck ? ", then \"Still up?\"" : "")")
                if let reason = draft.reason, !isEditing {
                    fact(reason.icon, "For \(reason.title.lowercased())")
                }
            }

            Text(draft.requiresCheckIn
                 ? "Check in after each alarm. A good morning moves you a step closer. A rough one holds your place. No guilt."
                 : "The plan moves a step every morning. Check-ins are optional.")
                .font(.subheadline).foregroundStyle(.secondary)
        }
    }

    // MARK: - Building blocks

    private func heading(_ title: String, _ subtitle: String?) -> some View {
        VStack(alignment: .leading, spacing: 8) {
            Text(title).font(.largeTitle.bold())
            if let subtitle { Text(subtitle).font(.body).foregroundStyle(.secondary) }
        }
        .padding(.top, 12)
    }

    private func wheel(_ selection: Binding<Date>) -> some View {
        DatePicker("", selection: selection, displayedComponents: .hourAndMinute)
            .datePickerStyle(.wheel)
            .labelsHidden()
            .frame(maxWidth: .infinity)
    }

    private func roundButton(_ icon: String, action: @escaping () -> Void) -> some View {
        Button(action: action) {
            Image(systemName: icon).font(.title2.weight(.semibold)).frame(width: 44, height: 44)
        }
        .buttonStyle(.glass)
        .buttonBorderShape(.circle)
        .accessibilityLabel(icon == "plus" ? "More sleep" : "Less sleep")
    }

    private func toggleLabel(_ title: String, _ detail: String) -> some View {
        VStack(alignment: .leading, spacing: 2) {
            Text(title).font(.body.weight(.medium))
            Text(detail).font(.subheadline).foregroundStyle(.secondary)
        }
    }

    private func bigTime(_ minute: Int) -> some View {
        Text(ShiftPlan.displayDate(minute), style: .time)
            .font(.system(.title, design: .rounded).weight(.semibold))
            .monospacedDigit()
    }

    private func fact(_ icon: String, _ text: String) -> some View {
        Label {
            Text(text)
        } icon: {
            Image(systemName: icon).foregroundStyle(ShiftStyle.accent)
        }
        .font(.body)
    }

    private func relativeDay(_ date: Date) -> String {
        Calendar.current.isDateInToday(date) ? "today" : Calendar.current.isDateInTomorrow(date) ? "tomorrow"
            : date.formatted(.dateTime.weekday(.wide))
    }
}

extension GoalDraft {
    static var `default`: GoalDraft {
        func time(_ h: Int, _ m: Int) -> Date { Calendar.current.date(bySettingHour: h, minute: m, second: 0, of: .now) ?? .now }
        return GoalDraft(usualWake: time(7, 30), targetWake: time(6, 0), sleepHours: 8, pace: .steady,
                         reason: nil, requiresCheckIn: true, windDownReminder: true)
    }

    init(program: ShiftProgram) {
        self.init(usualWake: program.startWakeTime, targetWake: program.targetWakeTime, sleepHours: program.sleepHours,
                  pace: ShiftPace(rawValue: program.stepMinutes) ?? .steady, reason: program.goalReason,
                  requiresCheckIn: program.requiresCheckIn, windDownReminder: program.windDownReminder,
                  maxSnoozes: program.maxSnoozes, wakeCheck: program.wakeCheck,
                  gentleSound: program.gentleSound, useHealth: program.useHealth)
    }
}

/// The whole shift at a glance: one dot per morning from today's time to the goal.
private struct PlanTimeline: View {
    let plan: ShiftPlan
    let startLabel: String
    let finish: Date

    var body: some View {
        let count = plan.totalSteps
        VStack(spacing: 14) {
            HStack {
                time(plan.wakeMinute(forStep: 1), startLabel)
                Spacer()
                time(plan.targetMinute, finish.formatted(.dateTime.month(.abbreviated).day()), alignment: .trailing)
            }
            GeometryReader { geo in
                let dot: CGFloat = count > 24 ? 6 : 9
                ZStack(alignment: .leading) {
                    Capsule().fill(ShiftStyle.accent.opacity(0.18)).frame(height: 3)
                    ForEach(0..<count, id: \.self) { i in
                        let x = count == 1 ? 0 : CGFloat(i) / CGFloat(count - 1) * (geo.size.width - dot)
                        Circle()
                            .fill(i == 0 || i == count - 1 ? ShiftStyle.accent : ShiftStyle.accent.opacity(0.45))
                            .frame(width: i == count - 1 ? dot + 5 : dot, height: i == count - 1 ? dot + 5 : dot)
                            .offset(x: i == count - 1 ? x - 2.5 : x)
                    }
                }
                .frame(maxHeight: .infinity)
            }
            .frame(height: 20)
        }
        .padding(20)
        .background(ShiftStyle.surface, in: RoundedRectangle(cornerRadius: 22, style: .continuous))
        .accessibilityElement(children: .combine)
    }

    private func time(_ minute: Int, _ caption: String, alignment: HorizontalAlignment = .leading) -> some View {
        VStack(alignment: alignment, spacing: 2) {
            Text(ShiftPlan.displayDate(minute), style: .time)
                .font(.system(.title2, design: .rounded).weight(.semibold)).monospacedDigit()
            Text(caption).font(.caption).foregroundStyle(.secondary)
        }
    }
}
