import SwiftUI
import UIKit
import NightStrideKit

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
        let app = UIApplication.shared
        var id = UIBackgroundTaskIdentifier.invalid
        id = app.beginBackgroundTask(withName: "nightstride.sync") {
            app.endBackgroundTask(id)
            id = .invalid
        }
        await model.syncIfDue()
        if id != .invalid { app.endBackgroundTask(id) }
    }

    var body: some Scene {
        WindowGroup {
            Text("NightStride")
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
