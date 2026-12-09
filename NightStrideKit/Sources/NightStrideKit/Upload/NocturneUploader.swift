import Foundation

public enum UploadError: Error, Equatable {
    case forbidden
    case validation(String)
    case server(Int)
    case network(String)
}

/// One call is one request; callers chunk to `NocturneUploader.maxRecords`.
public protocol RecordUploading: Sendable {
    func uploadSteps(_ r: [StepCountRecord]) async throws
    func uploadHeartRates(_ r: [HeartRateRecord]) async throws
}

public struct NocturneUploader: RecordUploading {
    public static let maxRecords = 1000
    private static let maxMessageLength = 300

    private let server: NocturneServer
    private let tokens: TokenManager
    private let transport: HTTPTransport

    public init(server: NocturneServer, tokens: TokenManager, transport: HTTPTransport) {
        self.server = server
        self.tokens = tokens
        self.transport = transport
    }

    public func uploadSteps(_ r: [StepCountRecord]) async throws {
        try await post(r, path: "api/v4/StepCount")
    }

    public func uploadHeartRates(_ r: [HeartRateRecord]) async throws {
        try await post(r, path: "api/v4/HeartRate")
    }

    private func post<R: Encodable>(_ records: [R], path: String) async throws {
        guard records.count <= Self.maxRecords else { throw UploadError.validation("too many records") }
        let body = try NocturneJSON.encoder.encode(records)

        var (data, status) = try await send(body, path: path, forceRefresh: false)
        if status == 401 {
            (data, status) = try await send(body, path: path, forceRefresh: true)
            if status == 401 { throw UploadError.forbidden }
        }
        switch status {
        case 200..<300: return
        case 403: throw UploadError.forbidden
        case 408, 429: throw UploadError.server(status)
        case 400..<500: throw UploadError.validation(Self.message(from: data))
        default: throw UploadError.server(status)
        }
    }

    private func send(_ body: Data, path: String, forceRefresh: Bool) async throws -> (Data, Int) {
        let token: String
        do {
            token = try await tokens.validAccessToken(forceRefresh: forceRefresh)
        } catch let error as AuthError {
            throw error
        } catch {
            throw UploadError.network(error.localizedDescription)
        }
        var request = URLRequest(url: server.baseURL.appendingPathComponent(path))
        request.httpMethod = "POST"
        request.setValue("Bearer \(token)", forHTTPHeaderField: "Authorization")
        request.setValue("application/json", forHTTPHeaderField: "Content-Type")
        request.httpBody = body
        do {
            let (data, response) = try await transport.send(request)
            return (data, response.statusCode)
        } catch {
            throw UploadError.network(error.localizedDescription)
        }
    }

    private static func message(from data: Data) -> String {
        var text = String(decoding: data, as: UTF8.self)
        if let object = try? JSONSerialization.jsonObject(with: data) as? [String: Any] {
            for key in ["title", "detail", "message"] {
                if let s = object[key] as? String, !s.isEmpty { text = s; break }
            }
        }
        return String(text.prefix(maxMessageLength))
    }
}
