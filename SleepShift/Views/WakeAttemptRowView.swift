import SwiftUI

struct WakeAttemptRowView: View {
    let attempt: WakeAttempt

    var body: some View {
        HStack(spacing: 14) {
            Image(systemName: attempt.outcome.icon)
                .font(.title3).foregroundStyle(ShiftStyle.accent).frame(width: 30)
                .accessibilityHidden(true)
            VStack(alignment: .leading, spacing: 2) {
                Text(attempt.scheduledTime, format: .dateTime.weekday(.wide).month(.abbreviated).day())
                    .font(.body.weight(.medium))
                Text(subtitle).font(.subheadline).foregroundStyle(.secondary)
            }
            Spacer()
            Text(attempt.scheduledTime, style: .time).font(.subheadline).foregroundStyle(.secondary).monospacedDigit()
        }
        .padding(.vertical, 4)
        .accessibilityElement(children: .combine)
    }

    private var subtitle: String {
        var parts = [attempt.outcome.title]
        if let rested = RestedScale.label(attempt.restedScore) { parts.append("felt \(rested.lowercased())") }
        return parts.joined(separator: " · ")
    }
}
