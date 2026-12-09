import SwiftUI
import UIKit
import NightStrideKit

final class AppDelegate: NSObject, UIApplicationDelegate {
    func application(_ application: UIApplication,
                     didFinishLaunchingWithOptions launchOptions: [UIApplication.LaunchOptionsKey: Any]? = nil) -> Bool {
        // First touch of AppServices: clears Keychain credentials left over from a previous install.
        _ = AppServices.shared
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
        // Health access is asked for at Connect, but a reinstall keeps no Keychain items (see
        // AppServices) and a user can reset access, so ask again whenever signed in. HealthKit
        // only shows the sheet when access is still undetermined.
        if model.isSignedIn {
            try? await AppServices.shared.health.requestAuthorization()
            await BackgroundCoordinator.shared.enableBackgroundDelivery()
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
