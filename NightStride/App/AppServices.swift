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

    private static let installedKey = "nightstride.installed"

    private init() {
        tokens = TokenManager(store: credentialStore, transport: transport)
        // Keychain items outlive an uninstall but UserDefaults don't, so a missing flag means a
        // fresh install: drop any old credentials so the user connects (and grants Health access)
        // again. The flag is set only once the clear worked; before first unlock the Keychain
        // refuses (and UserDefaults may read empty), so nothing is lost then.
        if !UserDefaults.standard.bool(forKey: Self.installedKey), (try? credentialStore.clear()) != nil {
            UserDefaults.standard.set(true, forKey: Self.installedKey)
        }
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

    /// The engine if one exists, without creating one (for stopping it on sign-out).
    var currentEngine: SyncEngine? { cachedEngine }

    /// Call after sign-in or sign-out so the next `engine()` uses the current server.
    func resetEngine() { cachedEngine = nil }
}
