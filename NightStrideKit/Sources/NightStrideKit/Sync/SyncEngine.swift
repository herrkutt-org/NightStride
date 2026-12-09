import Foundation

public enum SyncOutcome: Equatable, Sendable {
    case notDue
    case skippedLocked
    case signedOut
    case uploaded(steps: Int, heartRates: Int)
    case failed(String)
    case alreadyRunning
}

public actor SyncEngine {
    static let signedOutMessage = "Signed out. Reconnect to Nocturne."
    static let unavailableMessage = "Apple Health isn't available on this device."
    static let pausedMessage = "Upload paused. It'll continue next time."

    private let health: HealthSource
    private let uploader: RecordUploading
    private let state: SyncStateStore
    private let timeZone: @Sendable () -> TimeZone
    private let now: @Sendable () -> Date
    /// The in-flight run. Set before the first suspension point so a concurrent call sees it.
    private var current: Task<SyncOutcome, Never>?

    public init(health: HealthSource,
                uploader: RecordUploading,
                state: SyncStateStore,
                timeZone: @escaping @Sendable () -> TimeZone = { .autoupdatingCurrent },
                now: @escaping @Sendable () -> Date = Date.init) {
        self.health = health
        self.uploader = uploader
        self.state = state
        self.timeZone = timeZone
        self.now = now
    }

    /// Runs one sync, or returns `.alreadyRunning` if another caller's run is in flight.
    /// Cancelling the caller cancels the run.
    public func run(force: Bool) async -> SyncOutcome {
        guard current == nil else { return .alreadyRunning }
        let task = Task { await self.perform(force: force) }
        current = task
        let outcome = await withTaskCancellationHandler {
            await task.value
        } onCancel: {
            task.cancel()
        }
        if current == task { current = nil }
        return outcome
    }

    /// Cancels the in-flight run, if any, and returns once it has finished, so nothing it
    /// writes can land after this returns (call before resetting state on sign-out).
    public func stop() async {
        guard let task = current else { return }
        task.cancel()
        _ = await task.value
        if current == task { current = nil }
    }

    private func perform(force: Bool) async -> SyncOutcome {
        let start = now()
        var status = state.status()
        if !force && !SchedulePolicy.isDue(lastSuccess: status.lastSuccess, interval: state.interval, now: start) {
            return .notDue
        }

        status.lastAttempt = start
        var sentSteps = 0
        var sentHeartRates = 0
        var errors: [String] = []

        for kind in ActivityKind.allCases {
            do {
                let sent = try await sync(kind, now: start)
                if kind == .steps { sentSteps = sent } else { sentHeartRates = sent }
            } catch let error as UploadedPartially {
                // Chunks already uploaded count even though the kind failed.
                if kind == .steps { sentSteps = error.sent } else { sentHeartRates = error.sent }
                switch error.cause {
                case HealthSourceError.locked:
                    state.setStatus(status)
                    return .skippedLocked
                case AuthError.signedOut:
                    return finish(&status, steps: sentSteps, hr: sentHeartRates,
                                  error: Self.signedOutMessage, outcome: .signedOut)
                case HealthSourceError.unavailable:
                    return finish(&status, steps: sentSteps, hr: sentHeartRates,
                                  error: Self.unavailableMessage, outcome: .failed(Self.unavailableMessage))
                case is CancellationError:
                    return finish(&status, steps: sentSteps, hr: sentHeartRates,
                                  error: Self.pausedMessage, outcome: .failed(Self.pausedMessage))
                default:
                    errors.append(Self.message(for: error.cause))
                }
            } catch {
                errors.append(Self.message(for: error))
            }
        }

        if let first = errors.first {
            return finish(&status, steps: sentSteps, hr: sentHeartRates, error: first, outcome: .failed(first))
        }
        status.lastSuccess = start
        return finish(&status, steps: sentSteps, hr: sentHeartRates, error: nil,
                      outcome: .uploaded(steps: sentSteps, heartRates: sentHeartRates))
    }

    private func finish(_ status: inout SyncStatus, steps: Int, hr: Int,
                        error: String?, outcome: SyncOutcome) -> SyncOutcome {
        status.sentSteps = steps
        status.sentHeartRates = hr
        status.lastError = error
        state.setStatus(status)
        return outcome
    }

    private struct UploadedPartially: Error {
        let cause: Error
        let sent: Int
    }

    /// Reads, maps and uploads one kind. Returns the number of records uploaded.
    private func sync(_ kind: ActivityKind, now: Date) async throws -> Int {
        guard let window = SyncWindow.compute(highWaterMark: state.highWaterMark(kind), now: now) else {
            return 0
        }
        var sent = 0
        var received = 0
        do {
            try Task.checkCancellation()
            // Sorted so the per-chunk high-water mark never passes un-uploaded data.
            let buckets = try await health.buckets(kind, in: window).sorted { $0.start < $1.start }
            received = buckets.count
            let zone = timeZone()
            switch kind {
            case .steps:
                let records = RecordMapper.steps(buckets, timeZone: zone)
                for chunk in records.chunked(NocturneUploader.maxRecords) {
                    try Task.checkCancellation()
                    try await uploader.uploadSteps(chunk)
                    sent += chunk.count
                    if let last = chunk.last {
                        state.setHighWaterMark(last.timestamp.addingTimeInterval(BucketMath.length), for: kind)
                    }
                }
            case .heartRate:
                let records = RecordMapper.heartRates(buckets, timeZone: zone)
                for chunk in records.chunked(NocturneUploader.maxRecords) {
                    try Task.checkCancellation()
                    try await uploader.uploadHeartRates(chunk)
                    sent += chunk.count
                    if let last = chunk.last {
                        state.setHighWaterMark(last.timestamp.addingTimeInterval(BucketMath.length), for: kind)
                    }
                }
            }
        } catch {
            throw UploadedPartially(cause: error, sent: sent)
        }
        // No buckets at all is what denied or undetermined Health access looks like, so the mark
        // stays put and the backfill still happens once access is granted. The next window is
        // simply larger (still capped at 30 days by SyncWindow).
        if received > 0 { state.setHighWaterMark(window.end, for: kind) }
        return sent
    }

    private static func message(for error: Error) -> String {
        switch error {
        case UploadError.network:
            return "Couldn't reach Nocturne. Will try again later."
        case UploadError.forbidden:
            return "Nocturne refused access. Reconnect to fix permissions."
        case UploadError.validation(let message):
            return "Nocturne rejected the data: \(message)"
        case UploadError.server(let code):
            return "Nocturne had a problem (HTTP \(code)). Will try again later."
        default:
            return "Couldn't reach Nocturne. Will try again later."
        }
    }
}
