import Foundation

public struct SyncStatus: Codable, Sendable, Equatable {
    public var lastAttempt: Date?
    public var lastSuccess: Date?
    public var sentSteps: Int
    public var sentHeartRates: Int
    public var lastError: String?

    public init(lastAttempt: Date? = nil, lastSuccess: Date? = nil, sentSteps: Int = 0,
                sentHeartRates: Int = 0, lastError: String? = nil) {
        self.lastAttempt = lastAttempt
        self.lastSuccess = lastSuccess
        self.sentSteps = sentSteps
        self.sentHeartRates = sentHeartRates
        self.lastError = lastError
    }
}

public protocol SyncStateStore: AnyObject, Sendable {
    func highWaterMark(_ k: ActivityKind) -> Date?
    func setHighWaterMark(_ d: Date, for k: ActivityKind)
    func status() -> SyncStatus
    func setStatus(_ s: SyncStatus)
    var interval: UploadInterval { get set }
    /// Clears high-water marks and status (used on sign-out); keeps the interval.
    func reset()
}

public final class UserDefaultsSyncStateStore: SyncStateStore, @unchecked Sendable {
    private let defaults: UserDefaults
    private let lock = NSLock()

    public init(defaults: UserDefaults = .standard) {
        self.defaults = defaults
    }

    private func markKey(_ k: ActivityKind) -> String { "nightstride.mark.\(k.rawValue)" }
    private static let statusKey = "nightstride.status"
    private static let intervalKey = "nightstride.interval"

    public func highWaterMark(_ k: ActivityKind) -> Date? {
        lock.withLock {
            defaults.object(forKey: markKey(k)) == nil
                ? nil : Date(timeIntervalSince1970: defaults.double(forKey: markKey(k)))
        }
    }

    public func setHighWaterMark(_ d: Date, for k: ActivityKind) {
        lock.withLock { defaults.set(d.timeIntervalSince1970, forKey: markKey(k)) }
    }

    public func status() -> SyncStatus {
        lock.withLock {
            defaults.data(forKey: Self.statusKey)
                .flatMap { try? JSONDecoder().decode(SyncStatus.self, from: $0) } ?? SyncStatus()
        }
    }

    public func setStatus(_ s: SyncStatus) {
        lock.withLock {
            if let data = try? JSONEncoder().encode(s) { defaults.set(data, forKey: Self.statusKey) }
        }
    }

    public func reset() {
        lock.withLock {
            for kind in ActivityKind.allCases { defaults.removeObject(forKey: markKey(kind)) }
            defaults.removeObject(forKey: Self.statusKey)
        }
    }

    public var interval: UploadInterval {
        get {
            lock.withLock {
                defaults.string(forKey: Self.intervalKey).flatMap(UploadInterval.init(rawValue:)) ?? .default
            }
        }
        set { lock.withLock { defaults.set(newValue.rawValue, forKey: Self.intervalKey) } }
    }
}

public final class InMemorySyncStateStore: SyncStateStore, @unchecked Sendable {
    private let lock = NSLock()
    private var marks: [ActivityKind: Date] = [:]
    private var currentStatus = SyncStatus()
    private var currentInterval = UploadInterval.default

    public init() {}

    public func highWaterMark(_ k: ActivityKind) -> Date? { lock.withLock { marks[k] } }
    public func setHighWaterMark(_ d: Date, for k: ActivityKind) { lock.withLock { marks[k] = d } }
    public func status() -> SyncStatus { lock.withLock { currentStatus } }
    public func setStatus(_ s: SyncStatus) { lock.withLock { currentStatus = s } }
    public func reset() {
        lock.withLock {
            marks = [:]
            currentStatus = SyncStatus()
        }
    }
    public var interval: UploadInterval {
        get { lock.withLock { currentInterval } }
        set { lock.withLock { currentInterval = newValue } }
    }
}
