import Foundation

public enum UploadInterval: String, CaseIterable, Codable, Sendable {
    case oneHour, fourHours, twelveHours, daily

    public static let `default` = UploadInterval.daily

    public var seconds: TimeInterval {
        switch self {
        case .oneHour: 3_600
        case .fourHours: 4 * 3_600
        case .twelveHours: 12 * 3_600
        case .daily: 86_400
        }
    }

    public var label: String {
        switch self {
        case .oneHour: "1h"
        case .fourHours: "4h"
        case .twelveHours: "12h"
        case .daily: "Daily"
        }
    }
}
