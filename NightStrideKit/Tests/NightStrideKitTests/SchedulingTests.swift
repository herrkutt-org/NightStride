import Foundation
import Testing
@testable import NightStrideKit

private let now = Date(timeIntervalSince1970: 1_765_280_399)

@Test func firstRunBackfills30Days() {
    let w = SyncWindow.compute(highWaterMark: nil, now: now)
    #expect(w?.start == BucketMath.floor(now.addingTimeInterval(-30 * 86400)))
    #expect(w?.end == BucketMath.floor(now))
}

@Test func laterRunOverlapsTwoHours() {
    let mark = now.addingTimeInterval(-3600)
    let w = SyncWindow.compute(highWaterMark: mark, now: now)
    #expect(w?.start == mark.addingTimeInterval(-7200))
    #expect(w?.end == BucketMath.floor(now))
}

@Test func windowNilWhenClockWentBack() {
    #expect(SyncWindow.compute(highWaterMark: now.addingTimeInterval(3 * 3600), now: now) == nil)
}

@Test func firstRunNeverNil() {
    #expect(SyncWindow.compute(highWaterMark: nil, now: now) != nil)
}

@Test func chunksOf1000() {
    #expect(Array(0..<2500).chunked(1000).map(\.count) == [1000, 1000, 500])
}

@Test func dueWithTolerance() {
    #expect(SchedulePolicy.isDue(lastSuccess: now.addingTimeInterval(-86100), interval: .daily, now: now))
    #expect(!SchedulePolicy.isDue(lastSuccess: now.addingTimeInterval(-3600), interval: .daily, now: now))
    #expect(SchedulePolicy.isDue(lastSuccess: nil, interval: .daily, now: now))
}

@Test func nextRunIsLastPlusInterval() {
    let last = now.addingTimeInterval(-3600)
    #expect(SchedulePolicy.nextRun(lastSuccess: last, interval: .fourHours, now: now) == last.addingTimeInterval(4 * 3600))
    #expect(SchedulePolicy.nextRun(lastSuccess: nil, interval: .daily, now: now) == now)
    #expect(SchedulePolicy.nextRun(lastSuccess: now.addingTimeInterval(-200_000), interval: .daily, now: now) == now)
}

@Test func intervalLabelsAndDefault() {
    #expect(UploadInterval.allCases.map(\.label) == ["1h", "4h", "12h", "Daily"])
    #expect(UploadInterval.default == .daily)
    #expect(UploadInterval.oneHour.seconds == 3600)
}
