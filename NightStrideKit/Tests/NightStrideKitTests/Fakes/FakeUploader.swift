import Foundation
@testable import NightStrideKit

/// Records uploads. Can fail a specific call and can suspend the first upload until released.
actor FakeUploader: RecordUploading {
    private(set) var stepBatches: [[StepCountRecord]] = []
    private(set) var heartRateBatches: [[HeartRateRecord]] = []

    private var stepError: Error?
    private var heartRateFailure: (call: Int, error: Error)?
    private var gated = false
    private var gate: CheckedContinuation<Void, Never>?
    private var entered = false
    private var enteredWaiter: CheckedContinuation<Void, Never>?

    func failSteps(with error: Error?) { stepError = error }
    func failHeartRates(onCall call: Int, with error: Error) { heartRateFailure = (call, error) }
    func clearFailures() { stepError = nil; heartRateFailure = nil }
    func holdFirstUpload() { gated = true }

    /// Suspends until an upload has reached the gate.
    func waitUntilHeld() async {
        if entered { return }
        await withCheckedContinuation { enteredWaiter = $0 }
    }

    func release() {
        gated = false
        gate?.resume()
        gate = nil
    }

    func uploadSteps(_ r: [StepCountRecord]) async throws {
        await holdIfGated()
        if let stepError { throw stepError }
        stepBatches.append(r)
    }

    func uploadHeartRates(_ r: [HeartRateRecord]) async throws {
        await holdIfGated()
        if let f = heartRateFailure, f.call == heartRateBatches.count + 1 { throw f.error }
        heartRateBatches.append(r)
    }

    private func holdIfGated() async {
        guard gated else { return }
        entered = true
        enteredWaiter?.resume()
        enteredWaiter = nil
        await withCheckedContinuation { gate = $0 }
    }
}
