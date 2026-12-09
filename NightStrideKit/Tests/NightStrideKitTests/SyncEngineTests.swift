import Foundation
import Testing
@testable import NightStrideKit

private let now = Date(timeIntervalSince1970: 1_800_000_100)
private let windowEnd = Date(timeIntervalSince1970: 1_800_000_000)

private func makeBuckets(from start: Date, count: Int, value: Double = 10) -> [Bucket] {
    (0..<count).map { Bucket(start: start.addingTimeInterval(Double($0) * 300), value: value) }
}

private struct Rig {
    let health = FakeHealthSource()
    let uploader = FakeUploader()
    let state = InMemorySyncStateStore()
    let engine: SyncEngine

    init() {
        engine = SyncEngine(health: health, uploader: uploader, state: state,
                            timeZone: { TimeZone(secondsFromGMT: 0)! }, now: { now })
    }
}

@Suite struct SyncEngineTests {
    @Test func notDueReturnsEarly() async {
        let rig = Rig()
        rig.state.setStatus(SyncStatus(lastSuccess: now.addingTimeInterval(-3600)))
        let outcome = await rig.engine.run(force: false)
        #expect(outcome == .notDue)
        #expect(rig.health.calls.isEmpty)
    }

    @Test func forceIgnoresInterval() async {
        let rig = Rig()
        rig.state.setStatus(SyncStatus(lastSuccess: now.addingTimeInterval(-3600)))
        let outcome = await rig.engine.run(force: true)
        #expect(outcome == .uploaded(steps: 0, heartRates: 0))
        #expect(rig.health.calls.count == 2)
    }

    @Test func firstRunBackfillsAndAdvancesMarks() async {
        let rig = Rig()
        let start = windowEnd.addingTimeInterval(-SyncWindow.backfill)
        var steps = makeBuckets(from: start, count: 10)
        steps[3] = Bucket(start: steps[3].start, value: 0)
        rig.health.set(steps, for: .steps)
        rig.health.set(makeBuckets(from: start, count: 7, value: 62), for: .heartRate)

        let outcome = await rig.engine.run(force: false)

        #expect(outcome == .uploaded(steps: 9, heartRates: 7))
        let expected = DateInterval(start: start, end: windowEnd)
        #expect(rig.health.calls == [.init(kind: .steps, interval: expected),
                                     .init(kind: .heartRate, interval: expected)])
        #expect(rig.state.highWaterMark(.steps) == windowEnd)
        #expect(rig.state.highWaterMark(.heartRate) == windowEnd)
        let status = rig.state.status()
        #expect(status.lastSuccess == now)
        #expect(status.lastAttempt == now)
        #expect(status.sentSteps == 9)
        #expect(status.sentHeartRates == 7)
        #expect(status.lastError == nil)
    }

    @Test func chunksAt1000() async {
        let rig = Rig()
        let start = windowEnd.addingTimeInterval(-SyncWindow.backfill)
        rig.health.set(makeBuckets(from: start, count: 2500, value: 70), for: .heartRate)
        let outcome = await rig.engine.run(force: false)
        #expect(outcome == .uploaded(steps: 0, heartRates: 2500))
        let sizes = await rig.uploader.heartRateBatches.map(\.count)
        #expect(sizes == [1000, 1000, 500])
    }

    @Test func cancellationKeepsCompletedChunks() async {
        let rig = Rig()
        let start = windowEnd.addingTimeInterval(-SyncWindow.backfill)
        let buckets = makeBuckets(from: start, count: 2500, value: 70)
        rig.health.set(buckets, for: .heartRate)
        await rig.uploader.failHeartRates(onCall: 3, with: UploadError.network("offline"))

        let outcome = await rig.engine.run(force: false)

        #expect(outcome == .failed("Couldn't reach Nocturne. Will try again later."))
        let mark = buckets[1999].start.addingTimeInterval(300)
        #expect(rig.state.highWaterMark(.heartRate) == mark)
        // No step buckets came back, so the steps mark stays put (denied access looks like this).
        #expect(rig.state.highWaterMark(.steps) == nil)
        #expect(rig.state.status().lastSuccess == nil)
        #expect(rig.state.status().sentHeartRates == 2000)

        await rig.uploader.clearFailures()
        let retry = await rig.engine.run(force: true)
        #expect(retry == .uploaded(steps: 0, heartRates: 524)) // 500 remaining + 24 overlap buckets (2 h))
        let hrCall = rig.health.calls.last { $0.kind == .heartRate }
        #expect(hrCall?.interval.start == mark.addingTimeInterval(-SyncWindow.overlap))
    }

    @Test func unorderedBucketsDoNotAdvanceMarkPastUnuploadedData() async {
        let rig = Rig()
        let start = windowEnd.addingTimeInterval(-SyncWindow.backfill)
        let ordered = makeBuckets(from: start, count: 1500, value: 70)
        let shuffled = (0..<1500).map { ordered[($0 * 7919) % 1500] }
        #expect(shuffled != ordered)
        rig.health.set(shuffled, for: .heartRate)
        await rig.uploader.failHeartRates(onCall: 2, with: UploadError.network("offline"))

        let outcome = await rig.engine.run(force: false)

        #expect(outcome == .failed("Couldn't reach Nocturne. Will try again later."))
        let mark = ordered[999].start.addingTimeInterval(300)
        #expect(rig.state.highWaterMark(.heartRate) == mark)

        await rig.uploader.clearFailures()
        _ = await rig.engine.run(force: true)
        let retryWindow = rig.health.calls.last { $0.kind == .heartRate }!.interval
        #expect(ordered[1000...].allSatisfy { retryWindow.contains($0.start) })
        let uploaded = await rig.uploader.heartRateBatches.flatMap { $0 }.map(\.timestamp)
        #expect(Set(ordered.map(\.start)).isSubset(of: Set(uploaded)))
    }

    @Test func lockedHealthSkipsWithoutAdvancing() async {
        let rig = Rig()
        let previous = SyncStatus(lastSuccess: now.addingTimeInterval(-90_000), lastError: "old error")
        rig.state.setStatus(previous)
        let before = Date(timeIntervalSince1970: 1_799_000_000)
        rig.state.setHighWaterMark(before, for: .steps)
        rig.health.fail(.steps, with: HealthSourceError.locked)

        let outcome = await rig.engine.run(force: false)

        #expect(outcome == .skippedLocked)
        #expect(rig.state.highWaterMark(.steps) == before)
        #expect(rig.state.highWaterMark(.heartRate) == nil)
        var expected = previous
        expected.lastAttempt = now
        #expect(rig.state.status() == expected)
        #expect(rig.health.calls.count == 1)
    }

    @Test func signedOutStopsAndRecords() async {
        let rig = Rig()
        let start = windowEnd.addingTimeInterval(-SyncWindow.backfill)
        rig.health.set(makeBuckets(from: start, count: 5), for: .steps)
        rig.health.set(makeBuckets(from: start, count: 5, value: 60), for: .heartRate)
        await rig.uploader.failSteps(with: AuthError.signedOut)

        let outcome = await rig.engine.run(force: false)

        #expect(outcome == .signedOut)
        #expect(rig.state.status().lastError == "Signed out. Reconnect to Nocturne.")
        #expect(rig.state.status().lastSuccess == nil)
        #expect(rig.health.calls.map(\.kind) == [.steps])
        #expect(await rig.uploader.heartRateBatches.isEmpty)
    }

    @Test func overlappingRunsCoalesce() async {
        let rig = Rig()
        let start = windowEnd.addingTimeInterval(-SyncWindow.backfill)
        rig.health.set(makeBuckets(from: start, count: 4), for: .steps)
        await rig.uploader.holdFirstUpload()

        let first = Task { await rig.engine.run(force: true) }
        await rig.uploader.waitUntilHeld()
        let second = await rig.engine.run(force: true)
        #expect(second == .alreadyRunning)

        await rig.uploader.release()
        #expect(await first.value == .uploaded(steps: 4, heartRates: 0))
        #expect(await rig.uploader.stepBatches.count == 1)
        #expect(rig.health.calls.count == 2)
    }

    @Test func stepsAndHeartRateIndependent() async {
        let rig = Rig()
        let start = windowEnd.addingTimeInterval(-SyncWindow.backfill)
        rig.health.set(makeBuckets(from: start, count: 5), for: .steps)
        rig.health.set(makeBuckets(from: start, count: 6, value: 60), for: .heartRate)
        await rig.uploader.failSteps(with: UploadError.server(503))

        let outcome = await rig.engine.run(force: false)

        #expect(outcome == .failed("Nocturne had a problem (HTTP 503). Will try again later."))
        #expect(rig.state.highWaterMark(.steps) == nil)
        #expect(rig.state.highWaterMark(.heartRate) == windowEnd)
        let status = rig.state.status()
        #expect(status.sentSteps == 0)
        #expect(status.sentHeartRates == 6)
        #expect(status.lastSuccess == nil)
    }

    @Test func emptySourceLeavesMarkUnchanged() async {
        let rig = Rig()
        let before = Date(timeIntervalSince1970: 1_799_000_000)
        rig.state.setHighWaterMark(before, for: .steps)

        let outcome = await rig.engine.run(force: true)

        #expect(outcome == .uploaded(steps: 0, heartRates: 0))
        #expect(rig.state.highWaterMark(.steps) == before)
        #expect(rig.state.highWaterMark(.heartRate) == nil)
        // Still nil, so the next run backfills the full 30 days once access is granted.
        _ = await rig.engine.run(force: true)
        let hrCall = rig.health.calls.last { $0.kind == .heartRate }
        #expect(hrCall?.interval.start == windowEnd.addingTimeInterval(-SyncWindow.backfill))
    }

    @Test func nonEmptySourceAdvancesMarkToWindowEnd() async {
        let rig = Rig()
        let before = Date(timeIntervalSince1970: 1_799_000_000)
        rig.state.setHighWaterMark(before, for: .steps)
        // Only zero-step buckets: nothing is uploaded, but HealthKit did answer.
        rig.health.set(makeBuckets(from: before, count: 3, value: 0), for: .steps)

        let outcome = await rig.engine.run(force: true)

        #expect(outcome == .uploaded(steps: 0, heartRates: 0))
        #expect(rig.state.highWaterMark(.steps) == windowEnd)
    }

    @Test func stopDuringRunPreventsLaterWrites() async {
        let rig = Rig()
        let start = windowEnd.addingTimeInterval(-SyncWindow.backfill)
        rig.health.set(makeBuckets(from: start, count: 4), for: .steps)
        rig.health.set(makeBuckets(from: start, count: 4, value: 60), for: .heartRate)
        await rig.uploader.holdFirstUpload()

        let first = Task { await rig.engine.run(force: true) }
        await rig.uploader.waitUntilHeld()
        let stopping = Task { await rig.engine.stop() }
        // stop() must wait for the in-flight upload, so let it finish.
        await rig.uploader.release()
        await stopping.value
        rig.state.reset()

        let outcome = await first.value
        #expect(outcome == .failed("Upload paused. It'll continue next time."))
        #expect(rig.state.highWaterMark(.steps) == nil)
        #expect(rig.state.highWaterMark(.heartRate) == nil)
        #expect(rig.state.status() == SyncStatus())
        #expect(await rig.uploader.heartRateBatches.isEmpty)

        // A stopped engine can run again.
        let again = await rig.engine.run(force: true)
        #expect(again == .uploaded(steps: 4, heartRates: 4))
    }

    @Test func stopWhenIdleReturns() async {
        let rig = Rig()
        await rig.engine.stop()
        #expect(await rig.engine.run(force: true) == .uploaded(steps: 0, heartRates: 0))
    }

    @Test func cancellingTheCallerPausesTheRun() async {
        let rig = Rig()
        let start = windowEnd.addingTimeInterval(-SyncWindow.backfill)
        rig.health.set(makeBuckets(from: start, count: 4), for: .steps)
        rig.health.set(makeBuckets(from: start, count: 4, value: 60), for: .heartRate)
        await rig.uploader.holdFirstUpload()

        let first = Task { await rig.engine.run(force: true) }
        await rig.uploader.waitUntilHeld()
        first.cancel()
        await rig.uploader.release()

        #expect(await first.value == .failed("Upload paused. It'll continue next time."))
        #expect(await rig.uploader.heartRateBatches.isEmpty)
    }
}
