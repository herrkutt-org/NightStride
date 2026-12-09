import Foundation

public protocol HealthSource: Sendable {
    /// 5-minute buckets for `kind` covering `interval`, in any order (the engine sorts them).
    /// Throws `HealthSourceError`.
    func buckets(_ kind: ActivityKind, in interval: DateInterval) async throws -> [Bucket]
}

public enum HealthSourceError: Error, Equatable {
    /// Protected data is unavailable because the device is locked.
    case locked
    /// Apple Health is not available on this device.
    case unavailable
}
