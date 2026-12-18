import WidgetKit
import SwiftUI

// MARK: - Timeline

struct ShiftEntry: TimelineEntry {
    let date: Date
    let snapshot: WidgetSnapshot

    var checkInDue: Date? { snapshot.hasProgram ? snapshot.checkInDue(at: date) : nil }
    var nextAlarm: Date? { snapshot.isPaused ? nil : snapshot.nextAlarm(after: date) }
    var url: URL { checkInDue != nil ? WidgetSnapshot.checkInURL : WidgetSnapshot.homeURL }
}

struct ShiftProvider: TimelineProvider {
    func placeholder(in context: Context) -> ShiftEntry {
        ShiftEntry(date: .now, snapshot: .preview)
    }

    func getSnapshot(in context: Context, completion: @escaping (ShiftEntry) -> Void) {
        let snapshot = WidgetSnapshot.load()
        completion(ShiftEntry(date: .now, snapshot: context.isPreview && !snapshot.hasProgram ? .preview : snapshot))
    }

    /// One entry now, one the moment each alarm rings (switches to "check in"),
    /// and one when each check-in window closes.
    func getTimeline(in context: Context, completion: @escaping (Timeline<ShiftEntry>) -> Void) {
        let snapshot = WidgetSnapshot.load()
        let now = Date.now
        var dates: Set<Date> = [now]
        for alarm in snapshot.upcoming.prefix(4) where alarm > now {
            dates.insert(alarm)
            dates.insert(alarm.addingTimeInterval(WidgetSnapshot.checkInWindow))
        }
        if let due = snapshot.checkInDue {
            let expiry = due.addingTimeInterval(WidgetSnapshot.checkInWindow)
            if expiry > now { dates.insert(expiry) }
        }
        let entries = dates.sorted().map { ShiftEntry(date: $0, snapshot: snapshot) }
        completion(Timeline(entries: entries, policy: .atEnd))
    }
}

// MARK: - Widget

struct NextAlarmWidget: Widget {
    var body: some WidgetConfiguration {
        StaticConfiguration(kind: "NextAlarm", provider: ShiftProvider()) { entry in
            NextAlarmView(entry: entry)
                .environment(\.colorScheme, .dark)
                .containerBackground(for: .widget) { WidgetPalette.background }
                .widgetURL(entry.url)
        }
        .configurationDisplayName("Next alarm")
        .description("Your next wake-up, and a shortcut to check in after it rings.")
        .supportedFamilies([.systemSmall, .systemMedium, .accessoryRectangular, .accessoryCircular, .accessoryInline])
    }
}

@main
struct SleepShiftWidgetBundle: WidgetBundle {
    var body: some Widget { NextAlarmWidget() }
}

// MARK: - Views

enum WidgetPalette {
    static let accent = Color(red: 0.62, green: 0.65, blue: 1.0)
    static let background = LinearGradient(colors: [Color(red: 0.13, green: 0.14, blue: 0.3), Color(red: 0.04, green: 0.05, blue: 0.1)],
                                           startPoint: .top, endPoint: .bottom)
}

struct NextAlarmView: View {
    let entry: ShiftEntry
    @Environment(\.widgetFamily) private var family

    var body: some View {
        switch family {
        case .accessoryInline: inline
        case .accessoryCircular: circular
        case .accessoryRectangular: rectangular
        case .systemMedium: medium
        default: small
        }
    }

    // MARK: Home Screen

    @ViewBuilder private var small: some View {
        if let due = entry.checkInDue {
            VStack(alignment: .leading, spacing: 4) {
                Image(systemName: "sun.horizon.fill").font(.title2).foregroundStyle(WidgetPalette.accent)
                Spacer()
                Text("Good morning").font(.headline)
                Text("Did you get up at \(due.formatted(date: .omitted, time: .shortened))?")
                    .font(.caption).foregroundStyle(.secondary)
                checkInPill.padding(.top, 4)
            }
            .frame(maxWidth: .infinity, alignment: .leading)
        } else if let next = entry.nextAlarm {
            VStack(alignment: .leading, spacing: 2) {
                Label(dayLabel(next), systemImage: "alarm.fill")
                    .font(.caption.weight(.semibold)).foregroundStyle(WidgetPalette.accent)
                Spacer()
                Text(next, style: .time)
                    .font(.system(size: 34, weight: .semibold, design: .rounded))
                    .minimumScaleFactor(0.6).lineLimit(1)
                Text(entry.snapshot.stepText).font(.caption).foregroundStyle(.secondary)
            }
            .frame(maxWidth: .infinity, alignment: .leading)
        } else {
            emptyState
        }
    }

    @ViewBuilder private var medium: some View {
        if let due = entry.checkInDue {
            HStack(spacing: 16) {
                VStack(alignment: .leading, spacing: 4) {
                    Image(systemName: "sun.horizon.fill").font(.title).foregroundStyle(WidgetPalette.accent)
                    Spacer()
                    Text("How did this morning go?").font(.headline)
                    Text("Your alarm rang at \(due.formatted(date: .omitted, time: .shortened)).")
                        .font(.caption).foregroundStyle(.secondary)
                }
                Spacer()
                VStack {
                    Spacer()
                    checkInPill
                }
            }
        } else if let next = entry.nextAlarm {
            HStack(alignment: .bottom) {
                VStack(alignment: .leading, spacing: 2) {
                    Label(dayLabel(next), systemImage: "alarm.fill")
                        .font(.caption.weight(.semibold)).foregroundStyle(WidgetPalette.accent)
                    Spacer()
                    Text(next, style: .time)
                        .font(.system(size: 40, weight: .semibold, design: .rounded))
                        .minimumScaleFactor(0.6).lineLimit(1)
                    Text(entry.snapshot.stepText).font(.caption).foregroundStyle(.secondary)
                }
                Spacer()
                VStack(alignment: .trailing, spacing: 4) {
                    Image(systemName: "moon.stars.fill").foregroundStyle(WidgetPalette.accent)
                    Text("Bed by").font(.caption).foregroundStyle(.secondary)
                    Text(entry.snapshot.bedtime(before: next), style: .time).font(.headline)
                }
            }
        } else {
            emptyState
        }
    }

    private var checkInPill: some View {
        Text("Check in")
            .font(.caption.weight(.semibold))
            .foregroundStyle(.white)
            .padding(.horizontal, 12).padding(.vertical, 6)
            .background(Color(red: 0.36, green: 0.38, blue: 0.9), in: Capsule())
    }

    private var emptyState: some View {
        VStack(alignment: .leading, spacing: 6) {
            Image(systemName: entry.snapshot.isPaused ? "pause.circle.fill" : "sunrise.fill")
                .font(.title2).foregroundStyle(WidgetPalette.accent)
            Spacer()
            Text(entry.snapshot.isPaused ? "Paused" : entry.snapshot.hasProgram ? "No alarm set" : "Set up SleepShift")
                .font(.headline)
            Text(entry.snapshot.isPaused ? "Alarms are off" : "Open the app")
                .font(.caption).foregroundStyle(.secondary)
        }
        .frame(maxWidth: .infinity, alignment: .leading)
    }

    // MARK: Lock Screen

    @ViewBuilder private var inline: some View {
        if entry.checkInDue != nil {
            Label("Check in for this morning", systemImage: "sun.horizon")
        } else if let next = entry.nextAlarm {
            Label("\(dayLabel(next)) \(next.formatted(date: .omitted, time: .shortened))", systemImage: "alarm")
        } else {
            Label("SleepShift", systemImage: "sunrise")
        }
    }

    @ViewBuilder private var circular: some View {
        ZStack {
            AccessoryWidgetBackground()
            if entry.checkInDue != nil {
                VStack(spacing: 0) {
                    Image(systemName: "sun.horizon.fill").font(.title3)
                    Text("Check in").font(.system(size: 9, weight: .semibold))
                }
            } else if let next = entry.nextAlarm {
                VStack(spacing: 0) {
                    Image(systemName: "alarm.fill").font(.caption)
                    Text(next.formatted(.dateTime.hour(.defaultDigits(amPM: .omitted)).minute()))
                        .font(.system(.body, design: .rounded).weight(.semibold))
                        .minimumScaleFactor(0.6)
                }
            } else {
                Image(systemName: "sunrise.fill").font(.title3)
            }
        }
        .widgetAccentable()
    }

    @ViewBuilder private var rectangular: some View {
        if let due = entry.checkInDue {
            VStack(alignment: .leading, spacing: 1) {
                Label("Check in", systemImage: "sun.horizon.fill").font(.headline).widgetAccentable()
                Text("Alarm rang \(due.formatted(date: .omitted, time: .shortened))").font(.caption)
                Text("Tap to log it").font(.caption).foregroundStyle(.secondary)
            }
            .frame(maxWidth: .infinity, alignment: .leading)
        } else if let next = entry.nextAlarm {
            VStack(alignment: .leading, spacing: 1) {
                Label(dayLabel(next), systemImage: "alarm.fill").font(.caption).widgetAccentable()
                Text(next, style: .time).font(.system(.title2, design: .rounded).weight(.semibold))
                Text(entry.snapshot.stepText).font(.caption).foregroundStyle(.secondary)
            }
            .frame(maxWidth: .infinity, alignment: .leading)
        } else {
            Label(entry.snapshot.isPaused ? "Shift paused" : "Set up SleepShift", systemImage: "sunrise")
                .frame(maxWidth: .infinity, alignment: .leading)
        }
    }

    private func dayLabel(_ date: Date) -> String {
        let cal = Calendar.current
        if cal.isDate(date, inSameDayAs: entry.date) { return "Today" }
        if let tomorrow = cal.date(byAdding: .day, value: 1, to: entry.date), cal.isDate(date, inSameDayAs: tomorrow) { return "Tomorrow" }
        return date.formatted(.dateTime.weekday(.wide))
    }
}

extension WidgetSnapshot {
    static var preview: WidgetSnapshot {
        let next = Calendar.current.nextDate(after: .now, matching: DateComponents(hour: 7, minute: 10), matchingPolicy: .nextTime) ?? .now
        return WidgetSnapshot(hasProgram: true, isPaused: false, isComplete: false, step: 2, totalSteps: 9,
                              goalMinute: 360, sleepMinutes: 480, upcoming: [next], checkInDue: nil)
    }
}

#Preview("Small", as: .systemSmall) {
    NextAlarmWidget()
} timeline: {
    ShiftEntry(date: .now, snapshot: .preview)
    ShiftEntry(date: .now, snapshot: { var s = WidgetSnapshot.preview; s.checkInDue = .now.addingTimeInterval(-600); return s }())
}
