import SwiftUI
import SwiftData

struct HistoryView: View {
    @Query(sort: \WakeAttempt.scheduledTime, order: .reverse) private var attempts: [WakeAttempt]

    var body: some View {
        List {
            if attempts.isEmpty {
                ContentUnavailableView("No mornings yet", systemImage: "sunrise",
                                       description: Text("Check in after your first alarm and it'll show up here."))
                    .listRowBackground(Color.clear)
            } else {
                Section {
                    HStack {
                        stat("\(onTime)", "on time")
                        stat("\(attempts.count)", "mornings")
                        stat(rate, "success")
                    }
                    .padding(.vertical, 6)
                }
                Section {
                    ForEach(attempts) { WakeAttemptRowView(attempt: $0) }
                }
            }
        }
        .scrollContentBackground(.hidden)
        .background(ShiftStyle.background.ignoresSafeArea())
        .tint(ShiftStyle.accent)
        .navigationTitle("History")
        .navigationBarTitleDisplayMode(.large)
    }

    private var onTime: Int { attempts.filter { $0.outcome == .onTime }.count }

    private var rate: String {
        let counted = attempts.filter { $0.outcome != .rest && $0.outcome != .noResponse }
        guard !counted.isEmpty else { return "—" }
        return "\(Int(Double(onTime) / Double(counted.count) * 100))%"
    }

    private func stat(_ value: String, _ label: String) -> some View {
        VStack(spacing: 2) {
            Text(value).font(.title2.weight(.semibold)).monospacedDigit()
            Text(label).font(.caption).foregroundStyle(.secondary)
        }
        .frame(maxWidth: .infinity)
    }
}
