import Foundation
import Testing
@testable import NightStrideKit

private let t0 = Date(timeIntervalSince1970: 1_765_280_100)

private func d(_ iso: String) -> Date {
    let f = ISO8601DateFormatter()
    f.formatOptions = [.withInternetDateTime]
    return f.date(from: iso)!
}

@Test func floorsToFiveMinutes() {
    #expect(BucketMath.floor(Date(timeIntervalSince1970: 1_765_280_399)) == Date(timeIntervalSince1970: 1_765_280_100))
}

@Test func stepsSkipZeroAndRound() {
    let b = [Bucket(start: t0, value: 0), Bucket(start: t0 + 300, value: 41.6)]
    let r = RecordMapper.steps(b, timeZone: .gmt)
    #expect(r.count == 1)
    #expect(r[0].metric == 42)
    #expect(r[0].syncIdentifier == "nightstride:steps:\(Int(t0.timeIntervalSince1970) + 300)")
}

@Test func heartRateFields() {
    let r = RecordMapper.heartRates([Bucket(start: t0, value: 71.5)], timeZone: .gmt)[0]
    #expect(r.bpm == 72)
    #expect(r.accuracy == 0)
    #expect(r.dataSource == "nightstride")
    #expect(r.syncIdentifier == "nightstride:hr:\(Int(t0.timeIntervalSince1970))")
}

@Test func jsonHasOnlyAllowedKeys() throws {
    let data = try NocturneJSON.encoder.encode(RecordMapper.steps([Bucket(start: t0, value: 10)], timeZone: .gmt))
    let obj = try #require((JSONSerialization.jsonObject(with: data) as? [[String: Any]])?.first)
    #expect(Set(obj.keys) == ["timestamp", "utcOffset", "metric", "source", "device", "app", "dataSource", "syncIdentifier"])
    #expect(obj["device"] as? String == "iPhone")
    #expect(obj["app"] as? String == "NightStride")
    #expect(obj["source"] as? Int == 0)
    #expect((obj["timestamp"] as? String)?.hasSuffix("Z") == true)
}

@Test func heartRateJsonHasOnlyAllowedKeys() throws {
    let data = try NocturneJSON.encoder.encode(RecordMapper.heartRates([Bucket(start: t0, value: 70)], timeZone: .gmt))
    let obj = try #require((JSONSerialization.jsonObject(with: data) as? [[String: Any]])?.first)
    #expect(Set(obj.keys) == ["timestamp", "utcOffset", "bpm", "accuracy", "source", "device", "app", "dataSource", "syncIdentifier"])
}

@Test func utcOffsetPerBucketAcrossDST() {
    let tz = TimeZone(identifier: "America/Halifax")!
    let r = RecordMapper.steps([Bucket(start: d("2026-11-01T04:55:00Z"), value: 5), Bucket(start: d("2026-11-01T05:05:00Z"), value: 5)], timeZone: tz)
    #expect(r.map(\.utcOffset) == [-180, -240])
}
