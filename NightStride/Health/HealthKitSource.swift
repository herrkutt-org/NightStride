import Foundation
import HealthKit
import NightStrideKit

/// Reads 5-minute step and heart-rate aggregates from Apple Health (read-only).
/// Only the statistics' start date and value are read; never source, device or metadata.
final class HealthKitSource: HealthSource, @unchecked Sendable {
    private let store = HKHealthStore()

    private let steps = HKQuantityType(.stepCount)
    private let heartRate = HKQuantityType(.heartRate)

    func requestAuthorization() async throws {
        guard HKHealthStore.isHealthDataAvailable() else { throw HealthSourceError.unavailable }
        try await store.requestAuthorization(toShare: [], read: [steps, heartRate])
    }

    func buckets(_ kind: ActivityKind, in interval: DateInterval) async throws -> [Bucket] {
        guard HKHealthStore.isHealthDataAvailable() else { throw HealthSourceError.unavailable }
        let type: HKQuantityType
        let options: HKStatisticsOptions
        switch kind {
        case .steps: (type, options) = (steps, .cumulativeSum)
        case .heartRate: (type, options) = (heartRate, .discreteAverage)
        }
        let predicate = HKQuery.predicateForSamples(withStart: interval.start, end: interval.end,
                                                    options: .strictStartDate)
        let query = HKStatisticsCollectionQuery(quantityType: type,
                                                quantitySamplePredicate: predicate,
                                                options: options,
                                                anchorDate: Date(timeIntervalSince1970: 0),
                                                intervalComponents: DateComponents(minute: 5))
        // Captures only Sendable values (the run box, the interval and the kind); the unit is
        // built inside rather than captured.
        let run = QueryRun(store: store, query: query)
        query.initialResultsHandler = { @Sendable _, collection, error in
            if let error {
                run.finish(.failure(error))
                return
            }
            let beatsPerMinute = HKUnit.count().unitDivided(by: .minute())
            var buckets: [Bucket] = []
            collection?.enumerateStatistics(from: interval.start, to: interval.end) { statistics, _ in
                let quantity = kind == .steps ? statistics.sumQuantity() : statistics.averageQuantity()
                guard let quantity else { return }
                let value = kind == .steps
                    ? quantity.doubleValue(for: .count())
                    : quantity.doubleValue(for: beatsPerMinute)
                guard value > 0 else { return }
                buckets.append(Bucket(start: statistics.startDate, value: value))
            }
            run.finish(.success(buckets))
        }
        do {
            return try await withTaskCancellationHandler {
                try await withCheckedThrowingContinuation { (continuation: CheckedContinuation<[Bucket], Error>) in
                    run.start(continuation)
                }
            } onCancel: {
                run.cancel()
            }
        } catch {
            if (error as? HKError)?.code == .errorDatabaseInaccessible { throw HealthSourceError.locked }
            throw error
        }
    }
}

/// One statistics query's lifetime: resumes its continuation exactly once, from the results
/// handler or from cancellation (which also stops the query), whichever comes first.
/// `HKHealthStore.execute`/`stop` are thread-safe; the lock guards the mutable state. The query
/// reference is dropped once settled, breaking the query -> handler -> run -> query cycle.
private final class QueryRun: @unchecked Sendable {
    private let lock = NSLock()
    private let store: HKHealthStore
    private var query: HKQuery?
    private var continuation: CheckedContinuation<[Bucket], Error>?
    private var cancelled = false
    private var started = false

    init(store: HKHealthStore, query: HKQuery) {
        self.store = store
        self.query = query
    }

    func start(_ continuation: CheckedContinuation<[Bucket], Error>) {
        let toExecute: HKQuery? = lock.withLock {
            guard !cancelled, let query else { return nil }
            self.continuation = continuation
            started = true
            return query
        }
        if let toExecute {
            store.execute(toExecute)
        } else {
            continuation.resume(throwing: CancellationError())
        }
    }

    func finish(_ result: Result<[Bucket], Error>) {
        let pending = lock.withLock {
            let pending = continuation
            continuation = nil
            query = nil
            return pending
        }
        pending?.resume(with: result)
    }

    func cancel() {
        let (pending, toStop) = lock.withLock {
            cancelled = true
            let pending = continuation
            let toStop = started ? query : nil
            continuation = nil
            query = nil
            return (pending, toStop)
        }
        if let toStop { store.stop(toStop) }
        pending?.resume(throwing: CancellationError())
    }
}
