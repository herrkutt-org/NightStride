import Foundation

// Privacy-critical: these types define every field sent to the server.
// Do not add fields without updating the allowed-keys tests.

public struct StepCountRecord: Encodable, Equatable, Sendable {
    public let timestamp: Date
    public let utcOffset: Int
    public let metric: Int
    public let source: Int
    public let device: String
    public let app: String
    public let dataSource: String
    public let syncIdentifier: String

    enum CodingKeys: String, CodingKey {
        case timestamp, utcOffset, metric, source, device, app, dataSource, syncIdentifier
    }
}

public struct HeartRateRecord: Encodable, Equatable, Sendable {
    public let timestamp: Date
    public let utcOffset: Int
    public let bpm: Int
    public let accuracy: Int
    public let source: Int
    public let device: String
    public let app: String
    public let dataSource: String
    public let syncIdentifier: String

    enum CodingKeys: String, CodingKey {
        case timestamp, utcOffset, bpm, accuracy, source, device, app, dataSource, syncIdentifier
    }
}

public enum RecordMapper {
    /// Zero-step buckets are dropped. `utcOffset` is minutes at each bucket's own start.
    public static func steps(_ buckets: [Bucket], timeZone: TimeZone) -> [StepCountRecord] {
        buckets.compactMap { b in
            let metric = Int(b.value.rounded(.toNearestOrAwayFromZero))
            guard metric > 0 else { return nil }
            return StepCountRecord(
                timestamp: b.start,
                utcOffset: timeZone.secondsFromGMT(for: b.start) / 60,
                metric: metric,
                source: 0,
                device: "iPhone",
                app: "NightStride",
                dataSource: "nightstride",
                syncIdentifier: "nightstride:steps:\(Int(b.start.timeIntervalSince1970))")
        }
    }

    public static func heartRates(_ buckets: [Bucket], timeZone: TimeZone) -> [HeartRateRecord] {
        buckets.map { b in
            HeartRateRecord(
                timestamp: b.start,
                utcOffset: timeZone.secondsFromGMT(for: b.start) / 60,
                bpm: Int(b.value.rounded(.toNearestOrAwayFromZero)),
                accuracy: 0,
                source: 0,
                device: "iPhone",
                app: "NightStride",
                dataSource: "nightstride",
                syncIdentifier: "nightstride:hr:\(Int(b.start.timeIntervalSince1970))")
        }
    }
}

public enum NocturneJSON {
    /// ISO-8601 dates (UTC, `Z` suffix), sorted keys.
    public static let encoder: JSONEncoder = {
        let e = JSONEncoder()
        e.dateEncodingStrategy = .iso8601
        e.outputFormatting = [.sortedKeys]
        return e
    }()
}
