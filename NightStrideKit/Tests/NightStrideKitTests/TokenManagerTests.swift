import Foundation
import Testing
@testable import NightStrideKit

private let server = try! NocturneServer(userInput: "you.example.com")
private let fixedNow = Date(timeIntervalSince1970: 1_000_000)

private func bodyString(_ r: URLRequest) -> String { String(decoding: r.httpBody ?? Data(), as: UTF8.self) }

private func credentials(access: String = "at-old", refresh: String = "rt-old", expiresIn: TimeInterval) -> Credentials {
    Credentials(server: server, clientID: "abc",
                tokens: TokenSet(accessToken: access, refreshToken: refresh,
                                 expiresAt: fixedNow.addingTimeInterval(expiresIn)))
}

private let refreshBody = #"{"access_token":"at-new","refresh_token":"rt-new","token_type":"Bearer","expires_in":3600}"#

@Suite struct TokenManagerTests {
    @Test func returnsCachedTokenWhenFresh() async throws {
        let t = FakeTransport()
        let store = InMemoryCredentialStore(credentials(expiresIn: 61))
        let m = TokenManager(store: store, transport: t, now: { fixedNow })
        #expect(try await m.validAccessToken() == "at-old")
        #expect(await t.requests.isEmpty)
    }

    @Test func refreshesWhenNearExpiryAndSavesBeforeReturning() async throws {
        let t = FakeTransport(responses: [(200, refreshBody)])
        let store = InMemoryCredentialStore(credentials(expiresIn: 59))
        let m = TokenManager(store: store, transport: t, now: { fixedNow })
        let token = try await m.validAccessToken()
        #expect(token == "at-new")
        // The rotated refresh token is already persisted by the time the caller has the token.
        #expect(try store.load()?.tokens == TokenSet(accessToken: "at-new", refreshToken: "rt-new",
                                                      expiresAt: fixedNow.addingTimeInterval(3600)))
        let reqs = await t.requests
        #expect(reqs.count == 1)
        #expect(reqs[0].url?.path == "/api/oauth/token")
        #expect(bodyString(reqs[0]) == "grant_type=refresh_token&refresh_token=rt-old&client_id=abc")
    }

    @Test func concurrentCallersShareOneRefresh() async throws {
        let t = FakeTransport(responses: [(200, refreshBody)], delay: .milliseconds(200))
        let store = InMemoryCredentialStore(credentials(expiresIn: 0))
        let m = TokenManager(store: store, transport: t, now: { fixedNow })
        let tokens = try await withThrowingTaskGroup(of: String.self) { group in
            for _ in 0..<10 { group.addTask { try await m.validAccessToken() } }
            var out: [String] = []
            for try await token in group { out.append(token) }
            return out
        }
        #expect(tokens.count == 10)
        #expect(Set(tokens) == ["at-new"])
        let reqs = await t.requests.filter { $0.url?.path == "/api/oauth/token" }
        #expect(reqs.count == 1)
    }

    @Test func invalidGrantSignsOut() async throws {
        let t = FakeTransport(responses: [(400, #"{"error":"invalid_grant"}"#)])
        let store = InMemoryCredentialStore(credentials(expiresIn: 0))
        let m = TokenManager(store: store, transport: t, now: { fixedNow })
        await #expect(throws: AuthError.signedOut) { try await m.validAccessToken() }
        #expect(try store.load() == nil)
    }

    @Test func transientFailureKeepsCredentials() async throws {
        let t = FakeTransport(responses: [(503, "")])
        let original = credentials(expiresIn: 0)
        let store = InMemoryCredentialStore(original)
        let m = TokenManager(store: store, transport: t, now: { fixedNow })
        await #expect(throws: OAuthError.server(503, nil)) { try await m.validAccessToken() }
        #expect(try store.load() == original)
    }

    @Test func noCredentialsThrowsSignedOut() async throws {
        let m = TokenManager(store: InMemoryCredentialStore(nil), transport: FakeTransport(), now: { fixedNow })
        await #expect(throws: AuthError.signedOut) { try await m.validAccessToken() }
    }

    @Test func forceRefreshRefreshesFreshToken() async throws {
        let t = FakeTransport(responses: [(200, refreshBody)])
        let m = TokenManager(store: InMemoryCredentialStore(credentials(expiresIn: 3000)), transport: t, now: { fixedNow })
        #expect(try await m.validAccessToken(forceRefresh: true) == "at-new")
        #expect(await t.requests.count == 1)
    }

    @Test func signOutRevokesThenClears() async throws {
        let t = FakeTransport(responses: [(200, "")])
        let store = InMemoryCredentialStore(credentials(expiresIn: 3000))
        let m = TokenManager(store: store, transport: t, now: { fixedNow })
        await m.signOut()
        let reqs = await t.requests
        #expect(reqs.count == 1)
        #expect(reqs[0].url?.path == "/api/oauth/revoke")
        #expect(bodyString(reqs[0]) == "token=rt-old&token_type_hint=refresh_token&client_id=abc")
        #expect(try store.load() == nil)
    }

    @Test func signOutClearsEvenWhenRevokeFails() async throws {
        let t = FakeTransport(responses: [(500, "")])
        let store = InMemoryCredentialStore(credentials(expiresIn: 3000))
        let m = TokenManager(store: store, transport: t, now: { fixedNow })
        await m.signOut()
        #expect(await t.requests.count == 1)
        #expect(try store.load() == nil)
    }

    @Test func signOutDuringPendingRefreshDiscardsIt() async throws {
        let t = FakeTransport(responses: [(200, refreshBody), (200, "")], delay: .milliseconds(200))
        let store = InMemoryCredentialStore(credentials(expiresIn: 0))
        let m = TokenManager(store: store, transport: t, now: { fixedNow })
        let waiter = Task { try await m.validAccessToken() }
        while await t.requests.isEmpty { await Task.yield() }  // refresh request is in flight
        await m.signOut()
        let result = await waiter.result
        #expect(throws: (any Error).self) { try result.get() }
        #expect(try store.load() == nil)
    }

    @Test func refreshDuringSignOutRevokeIsRefused() async throws {
        let t = FakeTransport(responses: [(200, "")], delay: .milliseconds(200))
        let store = InMemoryCredentialStore(credentials(expiresIn: 0))
        let m = TokenManager(store: store, transport: t, now: { fixedNow })
        let signOut = Task { await m.signOut() }
        while await t.requests.isEmpty { await Task.yield() }  // revoke is in flight
        await #expect(throws: AuthError.signedOut) { try await m.validAccessToken() }
        await signOut.value
        let paths = await t.requests.compactMap { $0.url?.path }
        #expect(paths == ["/api/oauth/revoke"])
        #expect(try store.load() == nil)
    }

    @Test func failedSaveKeepsRotatedTokensAndRetries() async throws {
        let newer = #"{"access_token":"at-newer","refresh_token":"rt-newer","token_type":"Bearer","expires_in":3600}"#
        let t = FakeTransport(responses: [(200, refreshBody), (200, newer)])
        let store = FlakyCredentialStore(credentials(expiresIn: 0), failingSaves: 2)
        let m = TokenManager(store: store, transport: t, now: { fixedNow })

        #expect(try await m.validAccessToken() == "at-new")
        #expect(try store.load()?.tokens.refreshToken == "rt-old")  // save #1 failed

        // Save retry fails again (#2), but the cached rotated token is still used, not rt-old.
        #expect(try await m.validAccessToken(forceRefresh: true) == "at-newer")
        let reqs = await t.requests
        #expect(reqs.count == 2)
        #expect(bodyString(reqs[1]) == "grant_type=refresh_token&refresh_token=rt-new&client_id=abc")
        #expect(try store.load()?.tokens.refreshToken == "rt-newer")
    }

    @Test func failedSaveIsRetriedOnNextCall() async throws {
        let t = FakeTransport(responses: [(200, refreshBody)])
        let store = FlakyCredentialStore(credentials(expiresIn: 0), failingSaves: 1)
        let m = TokenManager(store: store, transport: t, now: { fixedNow })

        #expect(try await m.validAccessToken() == "at-new")
        #expect(try store.load()?.tokens.refreshToken == "rt-old")
        #expect(try await m.validAccessToken() == "at-new")
        #expect(await t.requests.count == 1)
        #expect(try store.load()?.tokens == TokenSet(accessToken: "at-new", refreshToken: "rt-new",
                                                      expiresAt: fixedNow.addingTimeInterval(3600)))
    }

    @Test func signOutRevokesUnsavedRotatedTokenAndForgetsIt() async throws {
        let t = FakeTransport(responses: [(200, refreshBody), (200, "")])
        let store = FlakyCredentialStore(credentials(expiresIn: 0), failingSaves: 1)
        let m = TokenManager(store: store, transport: t, now: { fixedNow })
        #expect(try await m.validAccessToken() == "at-new")
        await m.signOut()
        let reqs = await t.requests
        #expect(bodyString(reqs[1]) == "token=rt-new&token_type_hint=refresh_token&client_id=abc")
        #expect(try store.load() == nil)
        await #expect(throws: AuthError.signedOut) { try await m.validAccessToken() }
    }
}

/// An in-memory store whose first `failingSaves` saves throw.
private final class FlakyCredentialStore: CredentialStore, @unchecked Sendable {
    private let lock = NSLock()
    private var value: Credentials?
    private var failuresLeft: Int

    init(_ initial: Credentials?, failingSaves: Int) {
        value = initial
        failuresLeft = failingSaves
    }

    func load() throws -> Credentials? { lock.withLock { value } }
    func save(_ c: Credentials) throws {
        try lock.withLock {
            if failuresLeft > 0 {
                failuresLeft -= 1
                throw KeychainError(status: -25308)
            }
            value = c
        }
    }
    func clear() throws { lock.withLock { value = nil } }
}
