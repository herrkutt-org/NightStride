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

    var body: some Scene {
        WindowGroup {
            Text("NightStride")
                .task(id: scenePhase) {
                    if scenePhase == .active { await model.syncIfDue() }
                }
                .onChange(of: scenePhase) { _, phase in
                    if phase == .background { BackgroundCoordinator.shared.scheduleNextRefresh() }
                }
        }
    }
}
