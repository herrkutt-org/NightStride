import Foundation
import Security

public struct Credentials: Codable, Sendable, Equatable {
    public var server: NocturneServer
    public var clientID: String
    public var tokens: TokenSet

    public init(server: NocturneServer, clientID: String, tokens: TokenSet) {
        self.server = server
        self.clientID = clientID
        self.tokens = tokens
    }
}

public protocol CredentialStore: Sendable {
    func load() throws -> Credentials?
    func save(_ c: Credentials) throws
    func clear() throws
}

public struct KeychainError: Error, Equatable {
    public let status: OSStatus
}

/// One generic-password item holding the JSON-encoded `Credentials`.
public struct KeychainCredentialStore: CredentialStore {
    private static let service = "nightstride"
    private static let account = "credentials"

    public init() {}

    private var identity: [String: Any] {
        [
            kSecClass as String: kSecClassGenericPassword,
            kSecAttrService as String: Self.service,
            kSecAttrAccount as String: Self.account,
            kSecAttrSynchronizable as String: false,
        ]
    }

    public func load() throws -> Credentials? {
        var query = identity
        query[kSecReturnData as String] = true
        query[kSecMatchLimit as String] = kSecMatchLimitOne
        var result: CFTypeRef?
        let status = SecItemCopyMatching(query as CFDictionary, &result)
        if status == errSecItemNotFound { return nil }
        guard status == errSecSuccess, let data = result as? Data else { throw KeychainError(status: status) }
        return try JSONDecoder().decode(Credentials.self, from: data)
    }

    public func save(_ c: Credentials) throws {
        let data = try JSONEncoder().encode(c)
        let update = SecItemUpdate(identity as CFDictionary, [kSecValueData as String: data] as CFDictionary)
        if update == errSecSuccess { return }
        guard update == errSecItemNotFound else { throw KeychainError(status: update) }
        var add = identity
        add[kSecValueData as String] = data
        add[kSecAttrAccessible as String] = kSecAttrAccessibleAfterFirstUnlockThisDeviceOnly
        let status = SecItemAdd(add as CFDictionary, nil)
        guard status == errSecSuccess else { throw KeychainError(status: status) }
    }

    public func clear() throws {
        let status = SecItemDelete(identity as CFDictionary)
        guard status == errSecSuccess || status == errSecItemNotFound else { throw KeychainError(status: status) }
    }
}

/// For tests and previews.
public final class InMemoryCredentialStore: CredentialStore, @unchecked Sendable {
    private let lock = NSLock()
    private var value: Credentials?

    public init(_ initial: Credentials? = nil) { value = initial }

    public func load() throws -> Credentials? { lock.withLock { value } }
    public func save(_ c: Credentials) throws { lock.withLock { value = c } }
    public func clear() throws { lock.withLock { value = nil } }
}
