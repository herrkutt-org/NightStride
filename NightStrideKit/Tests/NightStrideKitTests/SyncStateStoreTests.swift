import Foundation
import Testing
@testable import NightStrideKit

private func populate(_ store: SyncStateStore) {
    store.setHighWaterMark(Date(timeIntervalSince1970: 1_000_000), for: .steps)
    store.setHighWaterMark(Date(timeIntervalSince1970: 2_000_000), for: .heartRate)
    store.setStatus(SyncStatus(lastAttempt: Date(), lastSuccess: Date(), sentSteps: 5,
                               sentHeartRates: 6, lastError: "x"))
    store.interval = .fourHours
}

private func expectReset(_ store: SyncStateStore) {
    #expect(store.highWaterMark(.steps) == nil)
    #expect(store.highWaterMark(.heartRate) == nil)
    #expect(store.status() == SyncStatus())
    #expect(store.interval == .fourHours)
}

@Test func inMemoryResetClearsMarksAndStatusKeepsInterval() {
    let store = InMemorySyncStateStore()
    populate(store)
    store.reset()
    expectReset(store)
}

@Test func userDefaultsResetClearsMarksAndStatusKeepsInterval() {
    let suite = "nightstride.tests.\(UUID().uuidString)"
    let defaults = UserDefaults(suiteName: suite)!
    defer { defaults.removePersistentDomain(forName: suite) }
    let store = UserDefaultsSyncStateStore(defaults: defaults)
    populate(store)
    store.reset()
    expectReset(store)
}
