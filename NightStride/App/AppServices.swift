import Foundation
import NightStrideKit

/// Owns the single set of long-lived objects so every caller shares one `SyncEngine`
/// (its run coalescing only works within one instance).
@MainActor
final class AppServices {
    static let shared = AppServices()

    let credentialStore = KeychainCredentialStore()
    let transport = URLSessionTransport()
    let tokens: TokenManager
    let state = UserDefaultsSyncStateStore()
    let health = HealthKitSource()
    private var cachedEngine: SyncEngine?

    private init() {
        tokens = TokenManager(store: credentialStore, transport: transport)
    }

    var isSignedIn: Bool { (try? credentialStore.load()) != nil }

    /// The shared engine, or nil when signed out.
    func engine() -> SyncEngine? {
        if let cachedEngine { return cachedEngine }
        guard let credentials = (try? credentialStore.load()) ?? nil else { return nil }
        let uploader = NocturneUploader(server: credentials.server, tokens: tokens, transport: transport)
        let engine = SyncEngine(health: health, uploader: uploader, state: state)
        cachedEngine = engine
        return engine
    }

    /// Call after sign-in or sign-out so the next `engine()` uses the current server.
    func resetEngine() { cachedEngine = nil }
}
