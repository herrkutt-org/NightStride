import Foundation

public enum ServerURLError: Error { case empty, notHTTPS, invalid }

public struct NocturneServer: Sendable, Equatable, Codable {
    public let baseURL: URL

    /// Accepts "host", "host:port" or "https://host/anything"; keeps only scheme, host and port.
    public init(userInput: String) throws(ServerURLError) {
        let trimmed = userInput.trimmingCharacters(in: .whitespacesAndNewlines)
        if trimmed.isEmpty { throw .empty }
        let withScheme = trimmed.contains("://") ? trimmed : "https://" + trimmed
        guard let parsed = URLComponents(string: withScheme), let host = parsed.host, !host.isEmpty,
              let scheme = parsed.scheme?.lowercased() else { throw .invalid }
        if scheme == "http" { throw .notHTTPS }
        if scheme != "https" { throw .invalid }
        var out = URLComponents()
        out.scheme = "https"
        out.host = host
        out.port = parsed.port
        guard let url = out.url else { throw .invalid }
        self.baseURL = url
    }

    /// True when `url` is an https link on this server's host, so a sign-in link sent by the
    /// server can be opened without sending the user somewhere else.
    public func isTrustedLink(_ url: URL) -> Bool {
        guard url.scheme?.lowercased() == "https",
              let host = url.host?.lowercased(), let own = baseURL.host?.lowercased() else { return false }
        return host == own
    }
}
