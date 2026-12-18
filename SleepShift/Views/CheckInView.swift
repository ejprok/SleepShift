import SwiftUI

/// The morning check-in: did you get up, and how rested do you feel?
struct CheckInView: View {
    let manager: SleepShiftManager
    let morning: QueuedAlarm
    @Environment(\.dismiss) private var dismiss

    @State private var outcome: WakeOutcome = .onTime
    @State private var rested = 0
    @State private var saving = false
    @State private var feedback: String?

    private let choices: [WakeOutcome] = [.onTime, .late, .missed, .rest]

    var body: some View {
        NavigationStack {
            VStack(spacing: 0) {
                ScrollView {
                    Group {
                        if let feedback { done(feedback) } else { form }
                    }
                    .padding(.horizontal, 24).padding(.top, 8)
                }
                .scrollBounceBehavior(.basedOnSize)

                Group {
                    if feedback != nil {
                        PrimaryButton("Done") { dismiss() }
                    } else {
                        PrimaryButton("Save", isBusy: saving) { save() }
                            .accessibilityIdentifier("checkin.save")
                    }
                }
                .padding(.horizontal, 24).padding(.bottom, 12)
            }
            .background(ShiftStyle.background.ignoresSafeArea())
            .toolbar {
                if feedback == nil {
                    ToolbarItem(placement: .topBarTrailing) { Button(role: .close) { dismiss() } }
                }
            }
        }
        .tint(ShiftStyle.accent)
        .task {
            outcome = manager.suggestedOutcome(for: morning)
            await manager.loadHealth(for: morning)
            outcome = manager.suggestedOutcome(for: morning)
        }
        .sensoryFeedback(.success, trigger: feedback)
    }

    private var form: some View {
        VStack(alignment: .leading, spacing: 28) {
            VStack(alignment: .leading, spacing: 8) {
                Text("Did you get up?").font(.largeTitle.bold())
                Text(alarmSummary).foregroundStyle(.secondary)
            }

            if !evidence.isEmpty {
                VStack(alignment: .leading, spacing: 10) {
                    ForEach(evidence, id: \.text) { item in
                        Label {
                            Text(item.text)
                        } icon: {
                            Image(systemName: item.icon).foregroundStyle(ShiftStyle.accent)
                        }
                        .font(.subheadline)
                    }
                }
                .frame(maxWidth: .infinity, alignment: .leading)
                .padding(16)
                .background(ShiftStyle.surface, in: RoundedRectangle(cornerRadius: 18, style: .continuous))
            }

            VStack(spacing: 10) {
                ForEach(choices) { choice in
                    ChoiceRow(icon: choice.icon, title: choice.title, isSelected: outcome == choice) {
                        withAnimation(.snappy) { outcome = choice }
                    }
                }
            }

            if outcome != .missed {
                VStack(alignment: .leading, spacing: 12) {
                    Text("How do you feel?").font(.headline)
                    HStack(spacing: 8) {
                        ForEach(1...5, id: \.self) { score in
                            Button { rested = rested == score ? 0 : score } label: {
                                Text(RestedScale.labels[score - 1])
                                    .font(.subheadline.weight(.medium))
                                    .lineLimit(1).minimumScaleFactor(0.8)
                                    .frame(maxWidth: .infinity).padding(.vertical, 12)
                                    .foregroundStyle(rested == score ? ShiftStyle.accent : .primary)
                                    .background(rested == score ? ShiftStyle.accent.opacity(0.15) : ShiftStyle.surface,
                                                in: Capsule())
                            }
                            .buttonStyle(.plain)
                            .accessibilityAddTraits(rested == score ? .isSelected : [])
                        }
                    }
                }
                .transition(.opacity)
            }
        }
    }

    private func done(_ message: String) -> some View {
        VStack(spacing: 20) {
            Image(systemName: outcome == .onTime ? "sun.max.fill" : "checkmark.circle.fill")
                .font(.system(size: 64)).foregroundStyle(ShiftStyle.accent)
                .symbolEffect(.bounce, value: feedback)
                .padding(.top, 80)
            Text(outcome == .onTime ? "Nice work" : "Got it").font(.largeTitle.bold())
            Text(message).font(.title3).foregroundStyle(.secondary).multilineTextAlignment(.center)
            if outcome != .missed && outcome != .rest {
                Label("Get some daylight in the next hour. It helps your body clock move.", systemImage: "sun.horizon")
                    .font(.subheadline).foregroundStyle(.secondary)
                    .padding(14)
                    .background(ShiftStyle.surface, in: RoundedRectangle(cornerRadius: 16, style: .continuous))
                    .padding(.top, 8)
            }
        }
        .frame(maxWidth: .infinity)
    }

    private func save() {
        saving = true
        Task {
            let message = await manager.checkIn(morning, outcome: outcome, rested: outcome == .missed ? 0 : rested)
            withAnimation(.snappy) { feedback = message }
            saving = false
        }
    }

    /// What SleepShift noticed on its own, so the check-in is mostly a confirmation.
    private var evidence: [(icon: String, text: String)] {
        let act = manager.activity(for: morning)
        var items: [(icon: String, text: String)] = []
        if act.confirmedUp == true {
            items.append(("checkmark.circle", "You answered \"Still up?\""))
        } else if act.recheckRang == true {
            items.append(("alarm.waves.left.and.right", "\"Still up?\" went unanswered, so the alarm rang again"))
        }
        if let health = manager.health(for: morning) {
            if let woke = health.wokeAt {
                items.append(("heart.fill", "Apple Health: woke at \(woke.formatted(date: .omitted, time: .shortened)) after \(ShiftPlan.durationText(Int(health.asleep / 60))) asleep"))
            }
            if health.wentBackToSleep {
                items.append(("moon.zzz", "Apple Health shows more sleep after the alarm"))
            }
        }
        return items
    }

    private var alarmSummary: String {
        let act = manager.activity(for: morning)
        var text = "Alarm at \(morning.date.formatted(date: .omitted, time: .shortened))"
        if let stopped = act.stoppedAt {
            text += " · up at \(stopped.formatted(date: .omitted, time: .shortened))"
        }
        if act.snoozeCount > 0 { text += " · snoozed \(act.snoozeCount)×" }
        return text
    }
}
