import Foundation

public enum ActivityKind: String, Sendable, CaseIterable {
    case steps, heartRate
}

/// A 5-minute aggregate. `start` is aligned to a Unix-epoch multiple of 300 s.
public struct Bucket: Sendable, Equatable {
    public let start: Date
    public let value: Double

    public init(start: Date, value: Double) {
        self.start = start
        self.value = value
    }
}

public enum BucketMath {
    public static let length: TimeInterval = 300

    /// Floors a date to the start of its 300 s bucket (Unix-epoch aligned).
    public static func floor(_ date: Date) -> Date {
        let seconds = date.timeIntervalSince1970
        return Date(timeIntervalSince1970: (seconds / length).rounded(.down) * length)
    }
}
