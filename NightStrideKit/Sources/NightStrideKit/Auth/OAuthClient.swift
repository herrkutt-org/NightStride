import Foundation

public struct TokenSet: Codable, Sendable, Equatable {
    public var accessToken: String
    public var refreshToken: String
    public var expiresAt: Date

    public init(accessToken: String, refreshToken: String, expiresAt: Date) {
        self.accessToken = accessToken
        self.refreshToken = refreshToken
        self.expiresAt = expiresAt
    }
}

public struct DeviceAuthorization: Sendable {
    public let deviceCode: String
    public let userCode: String
    public let verificationURI: URL
    public let verificationURIComplete: URL?
    public let expiresAt: Date
    public let interval: TimeInterval
}

public enum PollResult: Sendable, Equatable {
    case pending, slowDown, approved(TokenSet), expired, denied
}

public enum OAuthError: Error, Equatable {
    case invalidGrant, server(Int, String?), decoding
}

public struct OAuthClient: Sendable {
    public static let scope = "stepcount.readwrite heartrate.readwrite"

    private let server: NocturneServer
    private let transport: HTTPTransport
    private let now: @Sendable () -> Date

    public init(server: NocturneServer, transport: HTTPTransport, now: @escaping @Sendable () -> Date = Date.init) {
        self.server = server
        self.transport = transport
        self.now = now
    }

    // MARK: Wire types

    private struct RegisterResponse: Decodable { let clientId: String }
    private struct DeviceResponse: Decodable {
        let deviceCode: String
        let userCode: String
        let verificationUri: URL
        let verificationUriComplete: URL?
        let expiresIn: Double
        let interval: Double?
    }
    private struct TokenResponse: Decodable {
        let accessToken: String
        let refreshToken: String
        let expiresIn: Double
    }
    private struct ErrorResponse: Decodable { let error: String? }

    // MARK: API

    public func register() async throws -> String {
        let payload: [String: Any] = [
            "client_name": "NightStride",
            "software_id": "nightstride",
            "redirect_uris": [String](),
            "scope": Self.scope,
        ]
        var request = makeRequest("register")
        request.setValue("application/json", forHTTPHeaderField: "Content-Type")
        request.httpBody = try JSONSerialization.data(withJSONObject: payload)
        let (data, status) = try await perform(request)
        guard (200..<300).contains(status) else { throw serverError(data, status) }
        return try decode(RegisterResponse.self, from: data).clientId
    }

    public func startDeviceAuthorization(clientID: String) async throws -> DeviceAuthorization {
        let request = formRequest("device", [("client_id", clientID), ("scope", Self.scope)])
        let (data, status) = try await perform(request)
        guard (200..<300).contains(status) else { throw serverError(data, status) }
        let r = try decode(DeviceResponse.self, from: data)
        return DeviceAuthorization(
            deviceCode: r.deviceCode, userCode: r.userCode,
            verificationURI: r.verificationUri, verificationURIComplete: r.verificationUriComplete,
            expiresAt: now().addingTimeInterval(r.expiresIn), interval: r.interval ?? 5)
    }

    public func poll(clientID: String, deviceCode: String) async throws -> PollResult {
        let request = formRequest("token", [
            ("grant_type", "urn:ietf:params:oauth:grant-type:device_code"),
            ("device_code", deviceCode),
            ("client_id", clientID),
        ])
        let (data, status) = try await perform(request)
        if (200..<300).contains(status) { return .approved(try tokenSet(from: data)) }
        switch errorCode(data) {
        case "authorization_pending": return .pending
        case "slow_down": return .slowDown
        case "expired_token": return .expired
        case "access_denied": return .denied
        case "invalid_grant": throw OAuthError.invalidGrant
        default: throw serverError(data, status)
        }
    }

    public func refresh(clientID: String, refreshToken: String) async throws -> TokenSet {
        let request = formRequest("token", [
            ("grant_type", "refresh_token"),
            ("refresh_token", refreshToken),
            ("client_id", clientID),
        ])
        let (data, status) = try await perform(request)
        guard (200..<300).contains(status) else {
            if errorCode(data) == "invalid_grant" { throw OAuthError.invalidGrant }
            throw serverError(data, status)
        }
        return try tokenSet(from: data)
    }

    public func revoke(clientID: String, token: String) async throws {
        let request = formRequest("revoke", [
            ("token", token), ("token_type_hint", "refresh_token"), ("client_id", clientID),
        ])
        let (data, status) = try await perform(request)
        guard (200..<300).contains(status) else { throw serverError(data, status) }
    }

    // MARK: Helpers

    private func makeRequest(_ path: String) -> URLRequest {
        var request = URLRequest(url: server.baseURL.appendingPathComponent("api/oauth/\(path)"))
        request.httpMethod = "POST"
        request.setValue("application/json", forHTTPHeaderField: "Accept")
        return request
    }

    private func formRequest(_ path: String, _ fields: [(String, String)]) -> URLRequest {
        var request = makeRequest(path)
        request.setValue("application/x-www-form-urlencoded", forHTTPHeaderField: "Content-Type")
        let body = fields.map { "\(Self.formEncode($0.0))=\(Self.formEncode($0.1))" }.joined(separator: "&")
        request.httpBody = Data(body.utf8)
        return request
    }

    /// RFC 3986 unreserved set; everything else percent-encoded (space becomes %20).
    static func formEncode(_ s: String) -> String {
        let unreserved = CharacterSet(charactersIn: "ABCDEFGHIJKLMNOPQRSTUVWXYZabcdefghijklmnopqrstuvwxyz0123456789-._~")
        return s.addingPercentEncoding(withAllowedCharacters: unreserved) ?? s
    }

    private func perform(_ request: URLRequest) async throws -> (Data, Int) {
        let (data, response) = try await transport.send(request)
        return (data, response.statusCode)
    }

    private func decode<T: Decodable>(_ type: T.Type, from data: Data) throws -> T {
        let decoder = JSONDecoder()
        decoder.keyDecodingStrategy = .convertFromSnakeCase
        do { return try decoder.decode(type, from: data) } catch { throw OAuthError.decoding }
    }

    private func tokenSet(from data: Data) throws -> TokenSet {
        let r = try decode(TokenResponse.self, from: data)
        return TokenSet(accessToken: r.accessToken, refreshToken: r.refreshToken,
                        expiresAt: now().addingTimeInterval(r.expiresIn))
    }

    private func errorCode(_ data: Data) -> String? {
        try? decode(ErrorResponse.self, from: data).error
    }

    private func serverError(_ data: Data, _ status: Int) -> OAuthError {
        .server(status, errorCode(data))
    }
}
