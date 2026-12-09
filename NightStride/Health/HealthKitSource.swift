import Foundation
import HealthKit
import NightStrideKit

/// Reads 5-minute step and heart-rate aggregates from Apple Health (read-only).
/// Only the statistics' start date and value are read; never source, device or metadata.
final class HealthKitSource: HealthSource, @unchecked Sendable {
    private let store = HKHealthStore()

    private static let steps = HKQuantityType(.stepCount)
    private static let heartRate = HKQuantityType(.heartRate)
    private static let beatsPerMinute = HKUnit.count().unitDivided(by: .minute())

    func requestAuthorization() async throws {
        guard HKHealthStore.isHealthDataAvailable() else { throw HealthSourceError.unavailable }
        try await store.requestAuthorization(toShare: [], read: [Self.steps, Self.heartRate])
    }

    func buckets(_ kind: ActivityKind, in interval: DateInterval) async throws -> [Bucket] {
        guard HKHealthStore.isHealthDataAvailable() else { throw HealthSourceError.unavailable }
        let type: HKQuantityType
        let options: HKStatisticsOptions
        switch kind {
        case .steps: (type, options) = (Self.steps, .cumulativeSum)
        case .heartRate: (type, options) = (Self.heartRate, .discreteAverage)
        }
        let predicate = HKQuery.predicateForSamples(withStart: interval.start, end: interval.end,
                                                    options: .strictStartDate)
        let query = HKStatisticsCollectionQuery(quantityType: type,
                                                quantitySamplePredicate: predicate,
                                                options: options,
                                                anchorDate: Date(timeIntervalSince1970: 0),
                                                intervalComponents: DateComponents(minute: 5))
        do {
            return try await withCheckedThrowingContinuation { (continuation: CheckedContinuation<[Bucket], Error>) in
                query.initialResultsHandler = { _, collection, error in
                    if let error {
                        continuation.resume(throwing: error)
                        return
                    }
                    var buckets: [Bucket] = []
                    collection?.enumerateStatistics(from: interval.start, to: interval.end) { statistics, _ in
                        let quantity = kind == .steps ? statistics.sumQuantity() : statistics.averageQuantity()
                        guard let quantity else { return }
                        let value = kind == .steps
                            ? quantity.doubleValue(for: .count())
                            : quantity.doubleValue(for: Self.beatsPerMinute)
                        guard value > 0 else { return }
                        buckets.append(Bucket(start: statistics.startDate, value: value))
                    }
                    continuation.resume(returning: buckets)
                }
                store.execute(query)
            }
        } catch {
            if (error as? HKError)?.code == .errorDatabaseInaccessible { throw HealthSourceError.locked }
            throw error
        }
    }
}
