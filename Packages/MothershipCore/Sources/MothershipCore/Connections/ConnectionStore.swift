import Foundation

public enum ConnectionStoreError: Error, Equatable, Sendable {
    case corruptStorage
    case invalidAddress
    case invalidProxyHeaders
}

/// Connection metadata is kept in defaults; credentials and their destination binding stay in Keychain.
public final class ConnectionStore: @unchecked Sendable {
    private static let key = "connections.v1"
    private static let machinesKey = "machines.v1"
    private let defaults: UserDefaults
    private let keychain: any KeychainStoring
    private static let lock = NSLock()

    public init(defaults: UserDefaults, keychain: any KeychainStoring) {
        self.defaults = defaults
        self.keychain = keychain
    }

    public func all() throws -> [ServiceConnection] { try Self.lock.withLock { try readConnections() } }

    /// Passing nil credentials preserves the existing secret and its approved destinations.
    public func save(_ connection: ServiceConnection, credentials: ServiceCredentials?) throws {
        try Self.lock.withLock {
            var list: [ServiceConnection] = try readConnections()
            guard Self.valid(connection) else { throw ConnectionStoreError.invalidAddress }
            guard credentials?.hasValidProxyHeaders != false else { throw ConnectionStoreError.invalidProxyHeaders }
            if let index = list.firstIndex(where: { $0.id == connection.id }) {
                list[index] = connection
            } else {
                list.append(connection)
            }
            let data = try JSONEncoder().encode(list)
            if var credentials {
                credentials.approved = ApprovedDestinations(connection)
                try keychain.save(credentials, for: connection.id)
            }
            defaults.set(data, forKey: Self.key)
        }
    }

    func boundCredentials(for id: UUID) throws -> ServiceCredentials? { try keychain.load(for: id) }

    public func credentials(for id: UUID) throws -> ServiceCredentials? {
        var credentials = try boundCredentials(for: id)
        credentials?.approved = nil
        return credentials
    }

    public func delete(_ id: UUID) throws {
        try Self.lock.withLock {
            let list: [ServiceConnection] = try readConnections()
            let data = try JSONEncoder().encode(list.filter { $0.id != id })
            try keychain.delete(for: id)
            defaults.set(data, forKey: Self.key)
        }
    }

    public func reorder(_ ids: [UUID]) throws {
        try Self.lock.withLock {
            let list: [ServiceConnection] = try readConnections()
            let byID = Dictionary(uniqueKeysWithValues: list.map { ($0.id, $0) })
            var seen = Set<UUID>()
            let moved = ids.compactMap { id -> ServiceConnection? in
                guard seen.insert(id).inserted else { return nil }
                return byID[id]
            }
            try write(moved + list.filter { !seen.contains($0.id) }, key: Self.key)
        }
    }

    public func machines() throws -> [Machine] { try Self.lock.withLock { try readMachines() } }

    public func saveMachines(_ machines: [Machine]) throws {
        try Self.lock.withLock {
            let _: [Machine] = try readMachines()
            guard Self.validMachines(machines) else {
                throw ConnectionStoreError.invalidAddress
            }
            try write(machines, key: Self.machinesKey)
        }
    }

    private func readConnections() throws -> [ServiceConnection] {
        let list: [ServiceConnection] = try read(Self.key)
        guard Self.uniqueIDs(list.map(\.id)), list.allSatisfy(Self.valid) else {
            throw ConnectionStoreError.corruptStorage
        }
        return list
    }

    private func readMachines() throws -> [Machine] {
        let list: [Machine] = try read(Self.machinesKey)
        guard Self.validMachines(list) else { throw ConnectionStoreError.corruptStorage }
        return list
    }

    private static func uniqueIDs(_ ids: [UUID]) -> Bool { Set(ids).count == ids.count }

    private static func validMachines(_ machines: [Machine]) -> Bool {
        uniqueIDs(machines.map(\.id)) && machines.allSatisfy { validHost($0.local) && validHost($0.second) }
    }

    private func read<T: Decodable>(_ key: String) throws -> [T] {
        guard let value = defaults.object(forKey: key) else { return [] }
        guard let data = value as? Data, let list = try? JSONDecoder().decode([T].self, from: data) else {
            throw ConnectionStoreError.corruptStorage
        }
        return list
    }

    private func write<T: Encodable>(_ list: [T], key: String) throws {
        defaults.set(try JSONEncoder().encode(list), forKey: key)
    }

    private static func validURL(_ url: URL) -> Bool {
        guard let parts = try? AddressParser.validatedComponents(url.absoluteString),
              parts.scheme?.lowercased() == "http" || parts.scheme?.lowercased() == "https",
              parts.query == nil, parts.fragment == nil else { return false }
        return true
    }

    private static func validHost(_ host: String?) -> Bool {
        guard let host, !host.isEmpty else { return true }
        guard let parts = try? AddressParser.validatedComponents("http://" + host),
              parts.port == nil, parts.path.isEmpty, parts.query == nil, parts.fragment == nil else { return false }
        return true
    }

    private static func valid(_ connection: ServiceConnection) -> Bool {
        guard [connection.local, connection.second].compactMap({ $0 }).allSatisfy({ validURL($0.url) }) else { return false }
        guard let link = connection.link else { return true }
        guard (1...65535).contains(link.port),
              link.path.isEmpty || link.path.hasPrefix("/") else { return false }
        return [link.ownLocal, link.ownSecond].compactMap { $0 }.allSatisfy {
            $0.isEmpty || (URL(string: $0, encodingInvalidCharacters: false).map(validURL) ?? false)
        }
    }
}
