import Foundation
import Security

public protocol KeychainStoring: Sendable {
    func save(_ credentials: ServiceCredentials, for id: UUID) throws
    func load(for id: UUID) throws -> ServiceCredentials?
    func delete(for id: UUID) throws
}

public enum KeychainStoreError: Error, Equatable, Sendable {
    case keychain(OSStatus)
    case invalidData
}

/// Credentials are accessible only while the device is unlocked and cannot migrate to another device.
public struct KeychainStore: KeychainStoring {
    private let service: String
    private let update: @Sendable ([String: Any], [String: Any]) -> OSStatus
    private let add: @Sendable ([String: Any]) -> OSStatus
    private let read: @Sendable ([String: Any]) -> (OSStatus, Data?)
    private let remove: @Sendable ([String: Any]) -> OSStatus

    public init(service: String = "com.dylanmcmullen.mothership.credentials") {
        self.init(service: service, update: { SecItemUpdate($0 as CFDictionary, $1 as CFDictionary) },
                  add: { SecItemAdd($0 as CFDictionary, nil) }, read: { query in
            var result: CFTypeRef?
            let status = SecItemCopyMatching(query as CFDictionary, &result)
            return (status, result as? Data)
        }, remove: { SecItemDelete($0 as CFDictionary) })
    }

    init(service: String, update: @escaping @Sendable ([String: Any], [String: Any]) -> OSStatus,
         add: @escaping @Sendable ([String: Any]) -> OSStatus,
         read: @escaping @Sendable ([String: Any]) -> (OSStatus, Data?),
         remove: @escaping @Sendable ([String: Any]) -> OSStatus) {
        self.service = service
        self.update = update
        self.add = add
        self.read = read
        self.remove = remove
    }

    public func save(_ credentials: ServiceCredentials, for id: UUID) throws {
        guard let data = try? JSONEncoder().encode(credentials) else { throw KeychainStoreError.invalidData }
        let changes: [String: Any] = [kSecValueData as String: data,
                                      kSecAttrAccessible as String: kSecAttrAccessibleWhenUnlockedThisDeviceOnly]
        let query = baseQuery(id)
        let status = update(query, changes)
        if status == errSecSuccess { return }
        guard status == errSecItemNotFound else { throw KeychainStoreError.keychain(status) }
        let added = add(query.merging(changes) { _, new in new })
        let finalStatus = added == errSecDuplicateItem ? update(query, changes) : added
        guard finalStatus == errSecSuccess else { throw KeychainStoreError.keychain(finalStatus) }
    }

    public func load(for id: UUID) throws -> ServiceCredentials? {
        var query = baseQuery(id)
        query[kSecReturnData as String] = true
        let (status, data) = read(query)
        if status == errSecItemNotFound { return nil }
        guard status == errSecSuccess else { throw KeychainStoreError.keychain(status) }
        guard let data, let credentials = try? JSONDecoder().decode(ServiceCredentials.self, from: data) else {
            throw KeychainStoreError.invalidData
        }
        return credentials
    }

    public func delete(for id: UUID) throws {
        let status = remove(baseQuery(id))
        guard status == errSecSuccess || status == errSecItemNotFound else { throw KeychainStoreError.keychain(status) }
    }

    private func baseQuery(_ id: UUID) -> [String: Any] {
        var query: [String: Any] = [kSecClass as String: kSecClassGenericPassword,
                                    kSecAttrService as String: service,
                                    kSecAttrAccount as String: id.uuidString]
        #if os(macOS)
        query[kSecUseDataProtectionKeychain as String] = true
        #endif
        return query
    }
}
