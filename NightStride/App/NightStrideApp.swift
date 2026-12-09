import SwiftUI
import UIKit
import NightStrideKit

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

final class AppDelegate: NSObject, UIApplicationDelegate {
    func application(_ application: UIApplication,
                     didFinishLaunchingWithOptions launchOptions: [UIApplication.LaunchOptionsKey: Any]? = nil) -> Bool {
        BackgroundCoordinator.shared.registerAtLaunch()
        return true
    }
}

@main
struct NightStrideApp: App {
    @UIApplicationDelegateAdaptor(AppDelegate.self) private var appDelegate
    @Environment(\.scenePhase) private var scenePhase
    @State private var model = AppModel()

    /// Lets a sync that started in the foreground keep running briefly after backgrounding.
    private func runForegroundSync() async {
        let token = BackgroundTaskToken()
        token.id = UIApplication.shared.beginBackgroundTask(withName: "nightstride.sync") {
            // Expiration handler is @MainActor in the iOS 17+ SDK.
            token.end()
        }
        await model.syncIfDue()
        await model.refreshFigures()
        token.end()
    }

    var body: some Scene {
        WindowGroup {
            MainView(model: model)
                .onChange(of: scenePhase, initial: true) { _, phase in
                    switch phase {
                    case .active:
                        // Unstructured on purpose: leaving .active must not cancel a running sync.
                        Task { await runForegroundSync() }
                    case .background:
                        BackgroundCoordinator.shared.scheduleNextRefresh()
                    default:
                        break
                    }
                }
        }
    }
}
