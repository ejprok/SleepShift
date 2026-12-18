#if DEBUG
import SwiftUI
import SwiftData

/// Debug-only tools for testing alarms on a real device without waiting until morning.
struct DevSettingsView: View {
    @Bindable var manager: SleepShiftManager
    @Environment(\.dismiss) private var dismiss
    @State private var alarms: [SleepShiftManager.SystemAlarmInfo] = []
    @State private var message: String?
    @State private var busy = false

    var body: some View {
        NavigationStack {
            Form {
                Section {
                    Button("Ring a test alarm in 30 seconds", systemImage: "alarm") {
                        run { await manager.scheduleTestAlarm(in: 30) }
                    }
                    if let message {
                        Text(message).font(.footnote).foregroundStyle(.secondary)
                    }
                } footer: {
                    Text("Checks that alarms actually ring on this phone. Doesn't touch your plan.")
                }

                Section {
                    Toggle("Same-day testing", isOn: $manager.isDevMode)
                        .onChange(of: manager.isDevMode) { _, _ in
                            run { await manager.rebuildSchedule(); return nil }
                        }
                    if manager.isDevMode {
                        Stepper("Every \(manager.devModeIntervalMinutes) min",
                                value: $manager.devModeIntervalMinutes, in: 1...60)
                            .onChange(of: manager.devModeIntervalMinutes) { _, _ in
                                run { await manager.rebuildSchedule(); return nil }
                            }
                    }
                } header: {
                    Text("Timing")
                } footer: {
                    Text(manager.isDevMode
                         ? "Your plan's alarms ring every \(manager.devModeIntervalMinutes) min starting now, so you can run through several mornings today. Turn off to go back to real times."
                         : "Turn on to squeeze the plan's alarms into the next few minutes.")
                }

                Section {
                    LabeledContent("Permission", value: manager.authorizationDescription)
                    if let error = manager.lastScheduleError {
                        Text(error).font(.footnote).foregroundStyle(.red)
                    }
                    if alarms.isEmpty {
                        Text("iOS has no SleepShift alarms scheduled.").foregroundStyle(.secondary)
                    }
                    ForEach(alarms) { alarm in
                        HStack {
                            VStack(alignment: .leading, spacing: 2) {
                                Text(alarm.date.map { $0.formatted(.dateTime.weekday(.abbreviated).hour().minute().second()) } ?? "No fixed time")
                                    .monospacedDigit()
                                Text(alarm.isQueued ? "Plan" : "Test or snooze")
                                    .font(.caption).foregroundStyle(.secondary)
                            }
                            Spacer()
                            Text(alarm.state).font(.caption.monospaced()).foregroundStyle(.secondary)
                        }
                    }
                    Button("Refresh", systemImage: "arrow.clockwise") { reload() }
                } header: {
                    Text("Scheduled with iOS (\(alarms.count))")
                } footer: {
                    Text("This is what the system actually has, read back from AlarmKit, not just what SleepShift asked for.")
                }

                Section("Plan") {
                    if let program = manager.activeProgram {
                        LabeledContent("Current step", value: "\(program.currentStep) of \(program.totalDays)")
                        LabeledContent("Pending check-in",
                                       value: manager.pendingCheckIn.map { $0.date.formatted(date: .omitted, time: .shortened) } ?? "none")
                        Button("Reschedule alarms", systemImage: "arrow.triangle.2.circlepath") {
                            run { await manager.rebuildSchedule(); return nil }
                        }
                        Button("Pretend the next alarm just rang", systemImage: "forward.end") {
                            manager.simulateAlarmRang()
                            dismiss()
                        }
                        Button("End program", systemImage: "trash", role: .destructive) {
                            manager.endProgram()
                            dismiss()
                        }
                    } else {
                        Text("No active program").foregroundStyle(.secondary)
                    }
                }
            }
            .disabled(busy)
            .navigationTitle("Developer")
            .navigationBarTitleDisplayMode(.inline)
            .toolbar {
                ToolbarItem(placement: .confirmationAction) { Button(role: .close) { dismiss() } }
            }
            .onAppear(perform: reload)
        }
    }

    private func reload() {
        alarms = manager.systemAlarms()
    }

    private func run(_ work: @escaping () async -> String?) {
        busy = true
        Task {
            if let result = await work() { message = result }
            reload()
            busy = false
        }
    }
}
#endif
