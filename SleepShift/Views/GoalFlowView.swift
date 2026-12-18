import SwiftUI

/// A one-question-per-screen guided flow, used both for first-time setup and for changing your goal later.
struct GoalFlowView: View {
    enum Mode {
        case onboarding
        /// Editing an active shift; `currentMinute` is the wake time the user is on right now.
        case edit(currentMinute: Int)
    }

    private enum Page: Hashable { case welcome, reason, usual, goal, sleep, pace, checkIns, review }

    let mode: Mode
    let onFinish: (GoalDraft) -> Void
    var onCancel: (() -> Void)? = nil

    @State private var draft: GoalDraft
    @State private var index = 0
    @State private var finishing = false

    init(mode: Mode, draft: GoalDraft = .default, onFinish: @escaping (GoalDraft) -> Void, onCancel: (() -> Void)? = nil) {
        self.mode = mode
        self.onFinish = onFinish
        self.onCancel = onCancel
        _draft = State(initialValue: draft)
    }

    private var isEditing: Bool { if case .edit = mode { true } else { false } }

    private var pages: [Page] {
        isEditing ? [.usual, .goal, .sleep, .pace, .review]
                  : [.welcome, .reason, .usual, .goal, .sleep, .pace, .checkIns, .review]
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
        case .checkIns: checkInsPage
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

    private var reviewPage: some View {
        let p = plan()
        let finish = p.estimatedFinish(from: .now, currentStep: 1)
        let firstAlarm = p.upcomingMornings(from: .now, currentStep: 1, count: 1, holdStep: true).first?.date ?? .now
        return VStack(alignment: .leading, spacing: 32) {
            heading(isEditing ? "Your new plan" : "Your plan", nil)
            HStack(alignment: .firstTextBaseline) {
                bigTime(fromMinute)
                Spacer()
                Image(systemName: "arrow.right").font(.title2).foregroundStyle(ShiftStyle.accent)
                Spacer()
                bigTime(p.targetMinute)
            }
            VStack(alignment: .leading, spacing: 18) {
                fact("calendar", "\(p.totalSteps) mornings, done around \(finish.formatted(.dateTime.month(.wide).day()))")
                fact("alarm", "First alarm \(relativeDay(firstAlarm)) at \(firstAlarm.formatted(date: .omitted, time: .shortened))")
                fact("moon.stars", "\(draft.sleepHours.formatted(.number.precision(.fractionLength(0...1)))) hours of sleep a night")
            }
            if !isEditing {
                Text("Next, allow alarms and notifications so SleepShift can wake you.")
                    .font(.footnote).foregroundStyle(.secondary)
            }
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
                  requiresCheckIn: program.requiresCheckIn, windDownReminder: program.windDownReminder)
    }
}
