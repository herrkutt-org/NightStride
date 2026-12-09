import Foundation

public enum SchedulePolicy {
    public static let tolerance: TimeInterval = 300

    public static func isDue(lastSuccess: Date?, interval: UploadInterval, now: Date) -> Bool {
        guard let lastSuccess else { return true }
        return now.timeIntervalSince(lastSuccess) >= interval.seconds - tolerance
    }

    public static func nextRun(lastSuccess: Date?, interval: UploadInterval, now: Date) -> Date {
        guard let lastSuccess else { return now }
        return max(now, lastSuccess.addingTimeInterval(interval.seconds))
    }
}
