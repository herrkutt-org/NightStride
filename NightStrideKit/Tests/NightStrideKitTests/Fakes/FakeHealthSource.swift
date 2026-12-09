import Foundation
@testable import NightStrideKit

/// Returns a fixed list of buckets per kind (filtered to the requested interval) and records calls.
final class FakeHealthSource: HealthSource, @unchecked Sendable {
    struct Call: Equatable { let kind: ActivityKind; let interval: DateInterval }

    private let lock = NSLock()
    private var data: [ActivityKind: [Bucket]] = [:]
    private var errors: [ActivityKind: Error] = [:]
    private var recorded: [Call] = []

    func set(_ buckets: [Bucket], for kind: ActivityKind) { lock.withLock { data[kind] = buckets } }
    func fail(_ kind: ActivityKind, with error: Error?) { lock.withLock { errors[kind] = error } }
    var calls: [Call] { lock.withLock { recorded } }

    func buckets(_ kind: ActivityKind, in interval: DateInterval) async throws -> [Bucket] {
        let (error, result): (Error?, [Bucket]) = lock.withLock {
            recorded.append(Call(kind: kind, interval: interval))
            let all = data[kind] ?? []
            return (errors[kind], all.filter { $0.start >= interval.start && $0.start < interval.end })
        }
        if let error { throw error }
        return result
    }
}
