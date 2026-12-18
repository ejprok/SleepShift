import SwiftUI

/// Preferences for the active shift. Changing the goal itself happens in the guided goal flow.
struct SettingsView: View {
    let manager: SleepShiftManager
    var onStartOver: () -> Void
    @Environment(\.dismiss) private var dismiss

    @State private var draft = GoalDraft.default
    @State private var original = GoalDraft.default
    @State private var loaded = false
    @State private var saving = false
    @State private var editingGoal = false
    @State private var confirmEnd = false

    private var goalChanged: Bool {
        ShiftPlan.minute(of: draft.targetWake) != ShiftPlan.minute(of: original.targetWake)
            || ShiftPlan.minute(of: draft.usualWake) != ShiftPlan.minute(of: original.usualWake)
            || draft.pace != original.pace || draft.sleepHours != original.sleepHours
    }
    private var hasChanges: Bool {
        goalChanged || draft.requiresCheckIn != original.requiresCheckIn || draft.windDownReminder != original.windDownReminder
    }

    var body: some View {
        NavigationStack {
            Form {
                if let program = manager.activeProgram {
                    Section {
                        Button { editingGoal = true } label: { goalSummary }
                            .tint(.primary)
                    } header: {
                        Text("Goal")
                    } footer: {
                        if goalChanged { Text("Your new plan starts when you save.") }
                    }

                    Section("Mornings") {
                        Toggle("Wait for my check-in", isOn: $draft.requiresCheckIn)
                        Toggle("Bedtime reminder", isOn: $draft.windDownReminder)
                    }

                    if manager.alarmAccess != .allowed {
                        Section {
                            Button("Turn on alarms", systemImage: "alarm") {
                                if let url = URL(string: UIApplication.openSettingsURLString) { UIApplication.shared.open(url) }
                            }
                        } footer: {
                            Text("SleepShift can't ring until alarms are allowed in iPhone Settings.")
                        }
                    }

                    Section {
                        Button(program.isPaused ? "Resume shift" : "Pause shift",
                               systemImage: program.isPaused ? "play.fill" : "pause.fill") {
                            Task { await manager.setPaused(!program.isPaused); dismiss() }
                        }
                        Button("End shift", systemImage: "xmark.circle", role: .destructive) { confirmEnd = true }
                    }
                }
            }
            .navigationTitle("Settings")
            .navigationBarTitleDisplayMode(.inline)
            .toolbar {
                ToolbarItem(placement: .cancellationAction) {
                    Button(role: .close) { dismiss() }
                }
                ToolbarItem(placement: .confirmationAction) {
                    Button(role: .confirm) {
                        saving = true
                        Task { await manager.updateGoals(draft); dismiss() }
                    }
                    .disabled(!hasChanges || saving)
                }
            }
            .confirmationDialog("End this shift?", isPresented: $confirmEnd, titleVisibility: .visible) {
                Button("End shift", role: .destructive) {
                    manager.endProgram()
                    onStartOver()
                }
            } message: {
                Text("Upcoming alarms are cancelled. Your history stays.")
            }
            .fullScreenCover(isPresented: $editingGoal) {
                GoalFlowView(mode: .edit(currentMinute: manager.currentWakeMinute ?? 0), draft: draft,
                             onFinish: { newDraft in
                                 draft = newDraft
                                 editingGoal = false
                             },
                             onCancel: { editingGoal = false })
            }
            .onAppear(perform: load)
        }
        .tint(ShiftStyle.accent)
    }

    private var goalSummary: some View {
        HStack(spacing: 14) {
            Image(systemName: "sunrise.fill").font(.title2).foregroundStyle(ShiftStyle.accent).frame(width: 32)
            VStack(alignment: .leading, spacing: 3) {
                Text("Wake at \(draft.targetWake.formatted(date: .omitted, time: .shortened))").font(.headline)
                Text("From \(draft.usualWake.formatted(date: .omitted, time: .shortened)) · \(draft.pace.title) · \(draft.sleepHours.formatted(.number.precision(.fractionLength(0...1)))) h sleep")
                    .font(.subheadline).foregroundStyle(.secondary)
            }
            Spacer()
            Text("Change").font(.subheadline).foregroundStyle(ShiftStyle.accent)
        }
        .padding(.vertical, 6)
    }

    private func load() {
        guard !loaded, let program = manager.activeProgram else { return }
        loaded = true
        draft = GoalDraft(program: program)
        // In settings, "usual" means where the plan has you today.
        if let current = manager.currentWakeMinute { draft.usualWake = ShiftPlan.displayDate(current) }
        original = draft
    }
}
