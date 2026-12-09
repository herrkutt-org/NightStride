import Foundation

public enum AuthError: Error, Equatable {
    case signedOut
}

/// Hands out access tokens and refreshes them.
///
/// Nocturne rotates the refresh token on every use and revokes the whole grant if an old one is
/// replayed, so refresh is single-flight and the new tokens are persisted inside the refresh task,
/// before any waiting caller sees them. If that save fails they are kept on the actor, used in
/// place of the store's spent ones, and saved again on the next call.
public actor TokenManager {
    private static let refreshMargin: TimeInterval = 60

    private let store: CredentialStore
    private let transport: HTTPTransport
    private let now: @Sendable () -> Date
    private var refreshTask: Task<TokenSet, Error>?
    /// Rotated credentials the store failed to save. Preferred over the store (whose refresh
    /// token is already spent) until a save succeeds; cleared on sign-out.
    private var unsaved: Credentials?

    public init(store: CredentialStore, transport: HTTPTransport, now: @escaping @Sendable () -> Date = Date.init) {
        self.store = store
        self.transport = transport
        self.now = now
    }

    public func validAccessToken(forceRefresh: Bool = false) async throws -> String {
        if let task = refreshTask { return try await task.value.accessToken }
        retryUnsavedSave()
        guard let credentials = try unsaved ?? store.load() else { throw AuthError.signedOut }
        if !forceRefresh, credentials.tokens.expiresAt > now().addingTimeInterval(Self.refreshMargin) {
            return credentials.tokens.accessToken
        }
        let task = Task { try await self.refresh(credentials) }
        refreshTask = task
        return try await task.value.accessToken
    }

    public func signOut() async {
        // Everything up to the revoke runs without suspending: cancel any refresh and clear the
        // store first, so a caller entering during the revoke sees "signed out" and can neither
        // start a new refresh nor be handed the old access token.
        let credentials = unsaved ?? (try? store.load()) ?? nil
        unsaved = nil
        refreshTask?.cancel()
        refreshTask = nil
        try? store.clear()
        guard let credentials else { return }
        let client = OAuthClient(server: credentials.server, transport: transport, now: now)
        try? await client.revoke(clientID: credentials.clientID, token: credentials.tokens.refreshToken)
    }

    private func retryUnsavedSave() {
        guard let pending = unsaved else { return }
        if (try? store.save(pending)) != nil { unsaved = nil }
    }

    /// Runs on the actor. There is no suspension between the cancellation check and the save,
    /// so `signOut()` cannot interleave and have its cleared store overwritten.
    private func refresh(_ credentials: Credentials) async throws -> TokenSet {
        let client = OAuthClient(server: credentials.server, transport: transport, now: now)
        do {
            let tokens = try await client.refresh(clientID: credentials.clientID,
                                                  refreshToken: credentials.tokens.refreshToken)
            if Task.isCancelled { throw AuthError.signedOut }
            var updated = credentials
            updated.tokens = tokens
            // The old refresh token is spent, so a failed save must not lose the new one: keep it
            // in memory and retry the save on the next call.
            unsaved = updated
            retryUnsavedSave()
            refreshTask = nil
            return tokens
        } catch OAuthError.invalidGrant {
            if !Task.isCancelled { try? store.clear(); unsaved = nil; refreshTask = nil }
            throw AuthError.signedOut
        } catch {
            if !Task.isCancelled { refreshTask = nil }
            throw error
        }
    }
}
