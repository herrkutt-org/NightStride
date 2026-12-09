import Foundation
import Testing
@testable import NightStrideKit

private let server = try! NocturneServer(userInput: "you.example.com")
private let fixedNow = Date(timeIntervalSince1970: 1_000_000)
private let refreshBody = #"{"access_token":"at-new","refresh_token":"rt-new","token_type":"Bearer","expires_in":3600}"#

private func makeUploader(_ responses: [(Int, String)]) -> (NocturneUploader, FakeTransport) {
    let t = FakeTransport(responses: responses)
    let store = InMemoryCredentialStore(Credentials(
        server: server, clientID: "abc",
        tokens: TokenSet(accessToken: "at-old", refreshToken: "rt-old", expiresAt: fixedNow.addingTimeInterval(3600))))
    let tokens = TokenManager(store: store, transport: t, now: { fixedNow })
    return (NocturneUploader(server: server, tokens: tokens, transport: t), t)
}

private func stepRecords(_ n: Int) -> [StepCountRecord] {
    RecordMapper.steps((0..<n).map { Bucket(start: Date(timeIntervalSince1970: Double($0) * 300), value: 10) },
                       timeZone: TimeZone(secondsFromGMT: 0)!)
}

private func hrRecords(_ n: Int) -> [HeartRateRecord] {
    RecordMapper.heartRates((0..<n).map { Bucket(start: Date(timeIntervalSince1970: Double($0) * 300), value: 60) },
                            timeZone: TimeZone(secondsFromGMT: 0)!)
}

private func expectUploadError(_ expected: UploadError, _ body: () async throws -> Void) async {
    do { try await body(); Issue.record("expected \(expected)") }
    catch let e as UploadError { #expect(e == expected) }
    catch { Issue.record("unexpected error \(error)") }
}

@Suite struct UploaderTests {
    @Test func postsJSONArrayWithBearer() async throws {
        let (u, t) = makeUploader([(200, "")])
        try await u.uploadSteps(stepRecords(2))
        let reqs = await t.requests
        #expect(reqs.count == 1)
        #expect(reqs[0].httpMethod == "POST")
        #expect(reqs[0].url?.path == "/api/v4/StepCount")
        #expect(reqs[0].value(forHTTPHeaderField: "Authorization") == "Bearer at-old")
        #expect(reqs[0].value(forHTTPHeaderField: "Content-Type") == "application/json")
        let arr = try JSONSerialization.jsonObject(with: reqs[0].httpBody ?? Data()) as? [[String: Any]]
        #expect(arr?.count == 2)
    }

    @Test func heartRatePath() async throws {
        let (u, t) = makeUploader([(200, "")])
        try await u.uploadHeartRates(hrRecords(1))
        #expect(await t.requests[0].url?.path == "/api/v4/HeartRate")
    }

    @Test func retriesOnceAfter401WithForcedRefresh() async throws {
        let (u, t) = makeUploader([(401, ""), (200, refreshBody), (200, "")])
        try await u.uploadSteps(stepRecords(1))
        let reqs = await t.requests
        #expect(reqs.map { $0.url?.path } == ["/api/v4/StepCount", "/api/oauth/token", "/api/v4/StepCount"])
        #expect(reqs[2].value(forHTTPHeaderField: "Authorization") == "Bearer at-new")
    }

    @Test func second401MapsToForbidden() async {
        let (u, t) = makeUploader([(401, ""), (200, refreshBody), (401, "")])
        await expectUploadError(.forbidden) { try await u.uploadSteps(stepRecords(1)) }
        #expect(await t.requests.count == 3)
    }

    @Test func failedRefreshPropagatesSignedOut() async {
        let (u, _) = makeUploader([(401, ""), (400, #"{"error":"invalid_grant"}"#)])
        do { try await u.uploadSteps(stepRecords(1)); Issue.record("expected throw") }
        catch { #expect(error as? AuthError == .signedOut) }
    }

    @Test func maps403ToForbidden() async {
        let (u, _) = makeUploader([(403, "")])
        await expectUploadError(.forbidden) { try await u.uploadSteps(stepRecords(1)) }
    }

    @Test func maps400ToValidationWithServerMessage() async {
        let (u, _) = makeUploader([(400, #"{"title":"x"}"#)])
        await expectUploadError(.validation("x")) { try await u.uploadSteps(stepRecords(1)) }
        let (u2, _) = makeUploader([(422, "bad body")])
        await expectUploadError(.validation("bad body")) { try await u2.uploadSteps(stepRecords(1)) }
        let (u3, _) = makeUploader([(400, String(repeating: "a", count: 500))])
        await expectUploadError(.validation(String(repeating: "a", count: 300))) { try await u3.uploadSteps(stepRecords(1)) }
    }

    @Test func maps5xx() async {
        let (u, _) = makeUploader([(503, "")])
        await expectUploadError(.server(503)) { try await u.uploadSteps(stepRecords(1)) }
    }

    @Test func mapsTransportFailureToNetwork() async {
        struct Failing: HTTPTransport {
            func send(_ request: URLRequest) async throws -> (Data, HTTPURLResponse) { throw URLError(.notConnectedToInternet) }
        }
        let store = InMemoryCredentialStore(Credentials(
            server: server, clientID: "abc",
            tokens: TokenSet(accessToken: "at", refreshToken: "rt", expiresAt: fixedNow.addingTimeInterval(3600))))
        let u = NocturneUploader(server: server, tokens: TokenManager(store: store, transport: Failing(), now: { fixedNow }),
                                 transport: Failing())
        await expectUploadError(.network(URLError(.notConnectedToInternet).localizedDescription)) {
            try await u.uploadSteps(stepRecords(1))
        }
    }

    @Test func rejectsMoreThan1000() async {
        let (u, t) = makeUploader([(200, "")])
        await expectUploadError(.validation("too many records")) { try await u.uploadSteps(stepRecords(1001)) }
        #expect(await t.requests.isEmpty)
    }

    @Test func acceptsExactly1000() async throws {
        let (u, _) = makeUploader([(200, "")])
        try await u.uploadSteps(stepRecords(1000))
    }

    @Test func maps408And429ToRetryableServer() async {
        let (u, _) = makeUploader([(429, "slow down")])
        await expectUploadError(.server(429)) { try await u.uploadSteps(stepRecords(1)) }
        let (u2, _) = makeUploader([(408, "")])
        await expectUploadError(.server(408)) { try await u2.uploadSteps(stepRecords(1)) }
    }

    /// Fails token requests, answers uploads with the queued status.
    private struct TokenFailingTransport: HTTPTransport {
        let uploadStatus: Int
        func send(_ request: URLRequest) async throws -> (Data, HTTPURLResponse) {
            if request.url?.path == "/api/oauth/token" { throw URLError(.notConnectedToInternet) }
            return (Data(), HTTPURLResponse(url: request.url!, statusCode: uploadStatus, httpVersion: nil, headerFields: nil)!)
        }
    }

    private func uploader(expiresIn: TimeInterval, uploadStatus: Int) -> NocturneUploader {
        let t = TokenFailingTransport(uploadStatus: uploadStatus)
        let store = InMemoryCredentialStore(Credentials(
            server: server, clientID: "abc",
            tokens: TokenSet(accessToken: "at", refreshToken: "rt", expiresAt: fixedNow.addingTimeInterval(expiresIn))))
        return NocturneUploader(server: server, tokens: TokenManager(store: store, transport: t, now: { fixedNow }), transport: t)
    }

    @Test func proactiveRefreshConnectivityFailureMapsToNetwork() async {
        let u = uploader(expiresIn: 0, uploadStatus: 200)
        await expectUploadError(.network(URLError(.notConnectedToInternet).localizedDescription)) {
            try await u.uploadSteps(stepRecords(1))
        }
    }

    @Test func forcedRefreshConnectivityFailureMapsToNetwork() async {
        let u = uploader(expiresIn: 3600, uploadStatus: 401)
        await expectUploadError(.network(URLError(.notConnectedToInternet).localizedDescription)) {
            try await u.uploadSteps(stepRecords(1))
        }
    }
}
