import Foundation
import Testing
@testable import NightStrideKit

private let server = try! NocturneServer(userInput: "you.example.com")
private let fixedNow = Date(timeIntervalSince1970: 1_000_000)

private func bodyString(_ r: URLRequest) -> String { String(decoding: r.httpBody ?? Data(), as: UTF8.self) }

@Suite struct OAuthClientTests {
    @Test func serverURLNormalisation() throws {
        #expect(try NocturneServer(userInput: "you.example.com").baseURL.absoluteString == "https://you.example.com")
        #expect(try NocturneServer(userInput: "https://you.example.com/").baseURL.absoluteString == "https://you.example.com")
        #expect(try NocturneServer(userInput: "https://you.example.com/dashboard").baseURL.absoluteString == "https://you.example.com")
        #expect(try NocturneServer(userInput: "you.example.com:8443/x").baseURL.absoluteString == "https://you.example.com:8443")
        #expect(throws: ServerURLError.notHTTPS) { try NocturneServer(userInput: "http://you.example.com") }
        #expect(throws: ServerURLError.empty) { try NocturneServer(userInput: "  ") }
    }

    @Test func registerSendsMinimalJSON() async throws {
        let t = FakeTransport(responses: [(201, #"{"client_id":"abc"}"#)])
        let id = try await OAuthClient(server: server, transport: t, now: { fixedNow }).register()
        #expect(id == "abc")
        let r = await t.requests[0]
        #expect(r.url?.path == "/api/oauth/register")
        #expect(r.httpMethod == "POST")
        let json = try JSONSerialization.jsonObject(with: r.httpBody!) as! [String: Any]
        #expect(Set(json.keys) == ["client_name", "software_id", "redirect_uris", "scope"])
        #expect(json["client_name"] as? String == "NightStride")
        #expect(json["software_id"] as? String == "nightstride")
        #expect((json["redirect_uris"] as? [Any])?.isEmpty == true)
        #expect(json["scope"] as? String == OAuthClient.scope)
    }

    @Test func deviceStartIsFormEncoded() async throws {
        let t = FakeTransport(responses: [(200, #"{"device_code":"dc","user_code":"UC","verification_uri":"https://you.example.com/device","verification_uri_complete":"https://you.example.com/device?c=UC","expires_in":1800,"interval":5}"#)])
        let auth = try await OAuthClient(server: server, transport: t, now: { fixedNow }).startDeviceAuthorization(clientID: "abc")
        let r = await t.requests[0]
        #expect(r.url?.path == "/api/oauth/device")
        #expect(r.value(forHTTPHeaderField: "Content-Type") == "application/x-www-form-urlencoded")
        #expect(bodyString(r) == "client_id=abc&scope=stepcount.readwrite%20heartrate.readwrite")
        #expect(auth.deviceCode == "dc" && auth.userCode == "UC")
        #expect(auth.expiresAt == fixedNow.addingTimeInterval(1800))
        #expect(auth.interval == 5)
        #expect(auth.verificationURIComplete != nil)
    }

    @Test func pollMapsErrors() async throws {
        let cases: [(String, PollResult)] = [
            ("authorization_pending", .pending), ("slow_down", .slowDown),
            ("expired_token", .expired), ("access_denied", .denied),
        ]
        for (code, expected) in cases {
            let t = FakeTransport(responses: [(400, #"{"error":"\#(code)"}"#)])
            let res = try await OAuthClient(server: server, transport: t, now: { fixedNow }).poll(clientID: "abc", deviceCode: "dc")
            #expect(res == expected)
        }
        let t = FakeTransport(responses: [(200, #"{"access_token":"at","refresh_token":"rt","token_type":"Bearer","expires_in":3600}"#)])
        let res = try await OAuthClient(server: server, transport: t, now: { fixedNow }).poll(clientID: "abc", deviceCode: "dc")
        #expect(res == .approved(TokenSet(accessToken: "at", refreshToken: "rt", expiresAt: fixedNow.addingTimeInterval(3600))))
        let r = await t.requests[0]
        #expect(r.url?.path == "/api/oauth/token")
        #expect(bodyString(r).contains("grant_type=urn%3Aietf%3Aparams%3Aoauth%3Agrant-type%3Adevice_code"))
        #expect(bodyString(r).contains("device_code=dc"))
    }

    @Test func refreshInvalidGrant() async throws {
        let t = FakeTransport(responses: [(400, #"{"error":"invalid_grant"}"#)])
        await #expect(throws: OAuthError.invalidGrant) {
            try await OAuthClient(server: server, transport: t, now: { fixedNow }).refresh(clientID: "abc", refreshToken: "rt")
        }
    }

    @Test func revokePostsToken() async throws {
        let t = FakeTransport(responses: [(200, "")])
        try await OAuthClient(server: server, transport: t, now: { fixedNow }).revoke(clientID: "abc", token: "rt")
        let r = await t.requests[0]
        #expect(r.url?.path == "/api/oauth/revoke")
        #expect(bodyString(r).contains("token=rt"))
        #expect(bodyString(r).contains("token_type_hint=refresh_token"))
    }
}

@Suite struct VerificationURLTests {
    private let server = try! NocturneServer(userInput: "you.example.com:8443")

    @Test func acceptsHTTPSOnServerHost() {
        #expect(server.isTrustedLink(URL(string: "https://you.example.com/device?code=AB")!))
        #expect(server.isTrustedLink(URL(string: "https://YOU.example.com:8443/device")!))
    }

    @Test func rejectsOtherSchemesAndHosts() {
        #expect(!server.isTrustedLink(URL(string: "http://you.example.com/device")!))
        #expect(!server.isTrustedLink(URL(string: "https://evil.example.com/device")!))
        #expect(!server.isTrustedLink(URL(string: "https://you.example.com.evil.com/device")!))
        #expect(!server.isTrustedLink(URL(string: "nightstride://you.example.com")!))
        #expect(!server.isTrustedLink(URL(string: "mailto:you@you.example.com")!))
    }
}
