import Foundation
import HealthKit

/// Reads sleep from Apple Health (recorded by Apple Watch or iPhone sleep tracking) to
/// back up the morning check-in. SleepShift only reads; it never needs to write.
enum HealthSleep {
    struct Wake: Equatable {
        /// When Health says you last woke up around this alarm.
        var wokeAt: Date?
        /// Health shows more sleep after you tapped "I'm up".
        var wentBackToSleep: Bool
        /// Total time asleep in the night before.
        var asleep: TimeInterval
    }

    private static let store = HKHealthStore()
    private static let sleepType = HKCategoryType(.sleepAnalysis)

    static var isAvailable: Bool { HKHealthStore.isHealthDataAvailable() }

    /// Shows Apple's Health permission sheet. Returns false only if it couldn't be shown;
    /// Health never says whether read access was granted.
    @discardableResult
    static func requestAccess() async -> Bool {
        guard isAvailable else { return false }
        do {
            try await store.requestAuthorization(toShare: [], read: [sleepType])
            return true
        } catch {
            return false
        }
    }

    static func wake(alarm: Date, stoppedAt: Date?) async -> Wake? {
        guard isAvailable else { return nil }
        let start = alarm.addingTimeInterval(-14 * 3600)
        let end = min(alarm.addingTimeInterval(4 * 3600), .now)
        let predicate = HKQuery.predicateForSamples(withStart: start, end: end)
        let descriptor = HKSampleQueryDescriptor(
            predicates: [.categorySample(type: sleepType, predicate: predicate)],
            sortDescriptors: [SortDescriptor(\.startDate)])
        guard let samples = try? await descriptor.result(for: store) else { return nil }

        let asleepValues = HKCategoryValueSleepAnalysis.allAsleepValues.map(\.rawValue)
        let asleep = samples.filter { asleepValues.contains($0.value) }
        guard !asleep.isEmpty else { return nil }

        let upAt = stoppedAt ?? alarm
        let night = asleep.filter { $0.startDate < upAt.addingTimeInterval(15 * 60) }
        let after = asleep.filter {
            $0.startDate > upAt.addingTimeInterval(10 * 60) && $0.endDate.timeIntervalSince($0.startDate) >= 10 * 60
        }
        return Wake(
            wokeAt: night.map(\.endDate).max(),
            wentBackToSleep: !after.isEmpty,
            asleep: night.reduce(0) { $0 + $1.endDate.timeIntervalSince($1.startDate) })
    }
}
