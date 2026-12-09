import Foundation

public enum SyncWindow {
    public static let backfill: TimeInterval = 30 * 86_400
    public static let overlap: TimeInterval = 7_200

    /// The range to read and upload, ending at the start of the current (incomplete) bucket.
    /// Returns nil when the range is empty (for example the clock moved backwards).
    public static func compute(highWaterMark: Date?, now: Date) -> DateInterval? {
        let end = BucketMath.floor(now)
        let start = highWaterMark.map { $0.addingTimeInterval(-overlap) }
            ?? BucketMath.floor(now.addingTimeInterval(-backfill))
        guard start < end else { return nil }
        return DateInterval(start: start, end: end)
    }
}

public extension Array {
    func chunked(_ size: Int) -> [[Element]] {
        precondition(size > 0, "chunk size must be positive")
        return stride(from: 0, to: count, by: size).map { Array(self[$0..<Swift.min($0 + size, count)]) }
    }
}
