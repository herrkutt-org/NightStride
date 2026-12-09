import UIKit

/// Holds a `UIApplication` background task so it is ended exactly once, from the normal path
/// or from the expiration handler, whichever comes first.
@MainActor
final class BackgroundTaskToken {
    var id = UIBackgroundTaskIdentifier.invalid

    /// Ends the task once; later calls are no-ops.
    func end() {
        guard id != .invalid else { return }
        UIApplication.shared.endBackgroundTask(id)
        id = .invalid
    }
}
