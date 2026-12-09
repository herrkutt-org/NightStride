import BackgroundTasks
import Foundation
import HealthKit
import NightStrideKit
import UIKit

@MainActor
final class BackgroundCoordinator {
    static let shared = BackgroundCoordinator()
    static let taskID = Bundle.main.bundleIdentifier! + ".refresh"

    private let store = HKHealthStore()
    private var observers: [HKObserverQuery] = []

    private init() {}

    /// Must run before `application(_:didFinishLaunchingWithOptions:)` returns.
    func registerAtLaunch() {
        BGTaskScheduler.shared.register(forTaskWithIdentifier: Self.taskID, using: .main) { task in
            nonisolated(unsafe) let task = task
            MainActor.assumeIsolated {
                if let task = task as? BGAppRefreshTask {
                    BackgroundCoordinator.shared.handleRefresh(task)
                } else {
                    task.setTaskCompleted(success: false)
                }
            }
        }
        enableHealthObservers()
        Task { await enableBackgroundDelivery() }
        scheduleNextRefresh()
    }

    func scheduleNextRefresh() {
        let request = BGAppRefreshTaskRequest(identifier: Self.taskID)
        let state = AppServices.shared.state
        request.earliestBeginDate = SchedulePolicy.nextRun(lastSuccess: state.status().lastSuccess,
                                                           interval: state.interval, now: Date())
        try? BGTaskScheduler.shared.submit(request)
    }

    /// One observer query per type, created at every launch so HealthKit can wake the app.
    func enableHealthObservers() {
        guard observers.isEmpty, HKHealthStore.isHealthDataAvailable() else { return }
        for identifier in [HKQuantityTypeIdentifier.stepCount, .heartRate] {
            let type = HKQuantityType(identifier)
            // Runs on a HealthKit background queue, so it must not be main-actor isolated.
            // HealthKit's completion handler is called exactly once on every path: right away on
            // error, otherwise after the sync (which the expiration handler cuts short).
            let query = HKObserverQuery(sampleType: type, predicate: nil) { @Sendable _, completionHandler, error in
                nonisolated(unsafe) let done = completionHandler
                guard error == nil else { done(); return }
                Task { @MainActor in
                    await BackgroundCoordinator.shared.runForObserverWake()
                    done()
                }
            }
            store.execute(query)
            observers.append(query)
        }
    }

    /// Runs a sync inside a UIKit background task so an observer wake gets its time to upload.
    /// Returns once the run is over; on expiry the run is cancelled (it stops at the next chunk).
    private func runForObserverWake() async {
        let run = Task { @MainActor in _ = await AppServices.shared.engine()?.run(force: false) }
        let token = BackgroundTaskToken()
        token.id = UIApplication.shared.beginBackgroundTask(withName: "nightstride.observer") {
            // Expiration handler is @MainActor in the iOS 17+ SDK.
            run.cancel()
            token.end()
        }
        await run.value
        token.end()
    }

    /// Idempotent. Call at launch and again after HealthKit authorization is granted.
    /// Uses the completion-handler API, a synchronous call on the main actor, so the main-actor
    /// owned store never crosses into a nonisolated async SDK call.
    func enableBackgroundDelivery() async {
        guard HKHealthStore.isHealthDataAvailable() else { return }
        for identifier in [HKQuantityTypeIdentifier.stepCount, .heartRate] {
            store.enableBackgroundDelivery(for: HKQuantityType(identifier), frequency: .hourly) { @Sendable _, _ in }
        }
    }

    private func handleRefresh(_ task: BGAppRefreshTask) {
        let work = Task { @MainActor in
            var success = true
            if let engine = AppServices.shared.engine() {
                if case .failed = await engine.run(force: false) { success = false }
            }
            self.scheduleNextRefresh()
            task.setTaskCompleted(success: success)
        }
        task.expirationHandler = { @Sendable in work.cancel() }
    }
}
