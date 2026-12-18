#if DEBUG
import SwiftUI
import SwiftData

struct DevSettingsView: View {
    @Bindable var manager: SleepShiftManager
    @Environment(\.dismiss) private var dismiss

    var body: some View {
        NavigationStack {
            Form {
                Section {
                    Toggle("Compressed timing", isOn: $manager.isDevMode)
                    if manager.isDevMode {
                        Stepper("Interval: \(manager.devModeIntervalMinutes) min",
                                value: $manager.devModeIntervalMinutes, in: 1...60)
                    }
                } header: {
                    Text("Timing")
                } footer: {
                    Text("When on, queued alarms ring \(manager.devModeIntervalMinutes) min apart starting now, so a whole sequence can be tested in one sitting. Tap Reschedule after changing.")
                }

                Section("Program") {
                    if let program = manager.activeProgram {
                        LabeledContent("Current step", value: "\(program.currentStep) of \(program.totalDays)")
                        LabeledContent("Queued alarms", value: "\(manager.upcoming.count)")
                        LabeledContent("Pending check-in", value: manager.pendingCheckIn.map { $0.date.formatted(date: .omitted, time: .shortened) } ?? "none")
                        if let error = manager.lastScheduleError {
                            Text(error).font(.caption).foregroundStyle(.red)
                        }
                        Button("Reschedule alarms") { Task { await manager.rebuildSchedule() } }
                        Button("Pretend the next alarm just rang") {
                            manager.simulateAlarmRang()
                            dismiss()
                        }
                        Button("End program", role: .destructive) {
                            manager.endProgram()
                            dismiss()
                        }
                    } else {
                        Text("No active program").foregroundStyle(.secondary)
                    }
                }
            }
            .navigationTitle("Developer")
            .navigationBarTitleDisplayMode(.inline)
            .toolbar {
                ToolbarItem(placement: .confirmationAction) { Button("Done") { dismiss() } }
            }
        }
    }
}
#endif
