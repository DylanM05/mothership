import Foundation
import Testing
@testable import MothershipCore

private final class FakeKeychain: KeychainStoring, @unchecked Sendable {
    var items: [UUID: ServiceCredentials] = [:]
    var fail = false
    private(set) var accessCount = 0
    func save(_ credentials: ServiceCredentials, for id: UUID) throws {
        accessCount += 1
        if fail { throw Failure.failed }
        items[id] = credentials
    }
    func load(for id: UUID) throws -> ServiceCredentials? {
        accessCount += 1
        return items[id]
    }
    func delete(for id: UUID) throws {
        accessCount += 1
        if fail { throw Failure.failed }
        items.removeValue(forKey: id)
    }
    enum Failure: Error, Equatable { case failed }
}

struct ConnectionStoreTests {
    @Test func orderedCRUDAndBinding() throws {
        let suite = UUID().uuidString
        let defaults = UserDefaults(suiteName: suite)!
        defer { defaults.removePersistentDomain(forName: suite) }
        let keys = FakeKeychain()
        let store = ConnectionStore(defaults: defaults, keychain: keys)
        let a = ServiceConnection(kind: .sonarr, name: "A", local: ServiceAddress(url: URL(string: "https://example.com")!))
        let b = ServiceConnection(kind: .sonarr, name: "B")
        let credentials = ServiceCredentials(secret: .apiKey("secret-key"), customHeaders: ["Proxy": "secret-header"])
        try store.save(a, credentials: credentials)
        try store.save(b, credentials: nil)
        try store.reorder([b.id, b.id, UUID()])
        #expect(try store.all() == [b, a])
        var edited = a
        edited.local = ServiceAddress(url: URL(string: "https://other.example")!)
        try store.save(edited, credentials: nil)
        #expect(try store.credentials(for: a.id) == credentials)
        #expect(try store.boundCredentials(for: a.id)?.approved?.filter(edited).local == nil)
        let bytes = try #require(defaults.data(forKey: "connections.v1"))
        let text = String(decoding: bytes, as: UTF8.self)
        #expect(!text.contains("secret-key") && !text.contains("secret-header"))
        try store.delete(a.id)
        #expect(try store.all() == [b])
        #expect(try keys.load(for: a.id) == nil)
    }

    @Test func failuresPreserveExistingData() throws {
        let suite = UUID().uuidString
        let defaults = UserDefaults(suiteName: suite)!
        defer { defaults.removePersistentDomain(forName: suite) }
        let keys = FakeKeychain()
        let store = ConnectionStore(defaults: defaults, keychain: keys)
        let a = ServiceConnection(kind: .sonarr, name: "A")
        try store.save(a, credentials: nil)
        keys.fail = true
        var changed = a
        changed.name = "Changed"
        #expect(throws: FakeKeychain.Failure.failed) { try store.save(changed, credentials: ServiceCredentials(secret: .apiKey("x"))) }
        #expect(throws: FakeKeychain.Failure.failed) { try store.delete(a.id) }
        #expect(try store.all() == [a])
        let bad = Data("broken".utf8)
        defaults.set(bad, forKey: "connections.v1")
        #expect(throws: ConnectionStoreError.corruptStorage) { try store.all() }
        #expect(throws: ConnectionStoreError.corruptStorage) { try store.save(a, credentials: nil) }
        #expect(throws: ConnectionStoreError.corruptStorage) { try store.delete(a.id) }
        #expect(throws: ConnectionStoreError.corruptStorage) { try store.reorder([]) }
        #expect(defaults.data(forKey: "connections.v1") == bad)
        defaults.set(bad, forKey: "machines.v1")
        #expect(throws: ConnectionStoreError.corruptStorage) { try store.machines() }
        #expect(throws: ConnectionStoreError.corruptStorage) { try store.saveMachines([]) }
        #expect(defaults.data(forKey: "machines.v1") == bad)
    }

    @Test func rejectsInvalidProxyHeadersBeforeAccessingKeychainOrUpdatingMetadata() throws {
        let suite = UUID().uuidString
        let defaults = UserDefaults(suiteName: suite)!
        defer { defaults.removePersistentDomain(forName: suite) }
        let keys = FakeKeychain()
        let store = ConnectionStore(defaults: defaults, keychain: keys)
        let original = ServiceConnection(kind: .sonarr, name: "Original",
                                         local: ServiceAddress(url: URL(string: "https://original.example")!))
        let invalid = ServiceCredentials(secret: .apiKey("sample-service"),
                                         customHeaders: ["Authorization": "Bearer sample-service"])
        #expect(throws: ConnectionStoreError.invalidProxyHeaders) { try store.save(original, credentials: invalid) }
        #expect(keys.accessCount == 0)
        #expect(keys.items.isEmpty)
        #expect(defaults.object(forKey: "connections.v1") == nil)

        let valid = ServiceCredentials(secret: .apiKey("sample-service"),
                                       customHeaders: ["Authorization": "Bearer sample-proxy"])
        try store.save(original, credentials: valid)
        #expect(try store.credentials(for: original.id) == valid)
        let stored = try #require(keys.items[original.id])
        #expect(stored.approved == ApprovedDestinations(original))
        let accessCount = keys.accessCount
        let metadata = try #require(defaults.data(forKey: "connections.v1"))
        var edited = original
        edited.local = ServiceAddress(url: URL(string: "https://edited.example")!)
        #expect(throws: ConnectionStoreError.invalidProxyHeaders) { try store.save(edited, credentials: invalid) }
        #expect(keys.accessCount == accessCount)
        #expect(keys.items[original.id] == stored)
        #expect(defaults.data(forKey: "connections.v1") == metadata)
        #expect(try store.all() == [original])
    }

    @Test func legacyProxyHeadersRemainReadableAndPermitMetadataOnlyEdits() throws {
        let suite = UUID().uuidString
        let defaults = UserDefaults(suiteName: suite)!
        defer { defaults.removePersistentDomain(forName: suite) }
        let keys = FakeKeychain()
        let store = ConnectionStore(defaults: defaults, keychain: keys)
        let original = ServiceConnection(kind: .sonarr, name: "Original",
                                         local: ServiceAddress(url: URL(string: "https://original.example")!))
        let legacy = ServiceCredentials(secret: .apiKey("sample-service"), customHeaders: ["Host": "legacy.example"])
        var bound = legacy
        bound.approved = ApprovedDestinations(original)
        try store.save(original, credentials: nil)
        try keys.save(bound, for: original.id)

        #expect(try store.credentials(for: original.id) == legacy)
        let accessCount = keys.accessCount
        var edited = original
        edited.local = ServiceAddress(url: URL(string: "https://edited.example")!)
        try store.save(edited, credentials: nil)
        #expect(keys.accessCount == accessCount)
        #expect(try store.all() == [edited])
        #expect(try store.boundCredentials(for: original.id) == bound)
    }

    @Test func metadataErrorsTakePrecedenceOverInvalidProxyHeaders() throws {
        let suite = UUID().uuidString
        let defaults = UserDefaults(suiteName: suite)!
        defer { defaults.removePersistentDomain(forName: suite) }
        let keys = FakeKeychain()
        let store = ConnectionStore(defaults: defaults, keychain: keys)
        let connection = ServiceConnection(kind: .sonarr, name: "Example",
                                           local: ServiceAddress(url: URL(string: "ftp://invalid.example")!))
        let credentials = ServiceCredentials(secret: .apiKey("sample-service"), customHeaders: ["Host": "proxy.example"])
        #expect(throws: ConnectionStoreError.invalidAddress) { try store.save(connection, credentials: credentials) }
        let corrupt = Data("broken".utf8)
        defaults.set(corrupt, forKey: "connections.v1")
        #expect(throws: ConnectionStoreError.corruptStorage) { try store.save(connection, credentials: credentials) }
        #expect(defaults.data(forKey: "connections.v1") == corrupt)
        #expect(keys.accessCount == 0)
    }

    @Test func servicePathsRoundTripAndLegacyListRemainsEditable() throws {
        let suite = UUID().uuidString
        let defaults = UserDefaults(suiteName: suite)!
        defer { defaults.removePersistentDomain(forName: suite) }
        let keys = FakeKeychain()
        let store = ConnectionStore(defaults: defaults, keychain: keys)
        let at = try AddressParser.parse("https://example.com/tenant%40home")
        let question = try AddressParser.parse("https://example.com/tenant%3Fhome")
        let first = ServiceConnection(kind: .sonarr, name: "First", local: ServiceAddress(url: at),
                                      second: ServiceAddress(url: question))
        var linked = ServiceConnection(kind: .sonarr, name: "Linked")
        linked.link = MachineLink(machineID: UUID(), port: 80, ownLocal: at.absoluteString,
                                  ownSecond: question.absoluteString)
        try store.save(first, credentials: nil)
        try store.save(linked, credentials: nil)
        let reopened = ConnectionStore(defaults: defaults, keychain: keys)
        #expect(try reopened.all() == [first, linked])

        let ordinary = ServiceConnection(kind: .sonarr, name: "Ordinary")
        defaults.set(try JSONEncoder().encode([ordinary, first, linked]), forKey: "connections.v1")
        #expect(try reopened.all() == [ordinary, first, linked])
        var edited = first
        edited.name = "Edited"
        try reopened.save(edited, credentials: nil)
        #expect(try ConnectionStore(defaults: defaults, keychain: keys).all() == [ordinary, edited, linked])
    }

    @Test func decodedMachinePathResolvesAndSurvivesReopening() throws {
        let suite = UUID().uuidString
        let defaults = UserDefaults(suiteName: suite)!
        defer { defaults.removePersistentDomain(forName: suite) }
        let machine = Machine(name: "Host", local: "example.com", second: nil)
        let link = MachineLink(machineID: machine.id, port: 443, usesHTTPS: true, path: "/tenant@home?x#y")
        var connection = ServiceConnection(kind: .sonarr, name: "Linked", link: link)
        connection.resolve(machine)
        let url = try #require(connection.local?.url)
        let parts = try #require(URLComponents(url: url, resolvingAgainstBaseURL: false))
        #expect(parts.path == link.path)
        #expect(parts.user == nil && parts.password == nil && parts.query == nil && parts.fragment == nil)
        let store = ConnectionStore(defaults: defaults, keychain: FakeKeychain())
        try store.save(connection, credentials: nil)
        let reopened = ConnectionStore(defaults: defaults, keychain: FakeKeychain())
        #expect(try reopened.all() == [connection])
        let ordinary = ServiceConnection(kind: .sonarr, name: "Ordinary")
        defaults.set(try JSONEncoder().encode([ordinary, connection]), forKey: "connections.v1")
        #expect(try reopened.all() == [ordinary, connection])
    }

    @Test func rejectsCredentialsInAddressesAndOverrides() throws {
        let suite = UUID().uuidString
        let defaults = UserDefaults(suiteName: suite)!
        defer { defaults.removePersistentDomain(forName: suite) }
        let store = ConnectionStore(defaults: defaults, keychain: FakeKeychain())
        for address in ["https://user:password@example.com", "https://example.com/?token=secret", "https://example.com/#secret", "ftp://example.com", "https://example.com:65536"] {
            let connection = ServiceConnection(kind: .sonarr, name: "A", local: ServiceAddress(url: URL(string: address)!))
            #expect(throws: ConnectionStoreError.invalidAddress) { try store.save(connection, credentials: nil) }
            var linked = ServiceConnection(kind: .sonarr, name: "B")
            linked.link = MachineLink(machineID: UUID(), port: 80, ownLocal: address)
            #expect(throws: ConnectionStoreError.invalidAddress) { try store.save(linked, credentials: nil) }
        }
        #expect(throws: ConnectionStoreError.invalidAddress) {
            try store.saveMachines([Machine(name: "host", local: "user:password@example.com", second: nil)])
        }
        let machine = Machine(name: "host", local: "example.com", second: nil)
        try store.saveMachines([machine])
        #expect(try store.machines() == [machine])
    }

    @Test func rejectsInvalidMachineLinkValues() throws {
        let suite = UUID().uuidString
        let defaults = UserDefaults(suiteName: suite)!
        defer { defaults.removePersistentDomain(forName: suite) }
        let store = ConnectionStore(defaults: defaults, keychain: FakeKeychain())
        var connection = ServiceConnection(kind: .sonarr, name: "A")
        for port in [0, -1, 65536] {
            connection.link = MachineLink(machineID: UUID(), port: port)
            #expect(throws: ConnectionStoreError.invalidAddress) { try store.save(connection, credentials: nil) }
        }
        var link = MachineLink(machineID: UUID(), port: 80)
        link.path = "relative/path"
        connection.link = link
        #expect(throws: ConnectionStoreError.invalidAddress) { try store.save(connection, credentials: nil) }
        link.path = "/valid"
        link.ownLocal = "https://nas/a b"
        connection.link = link
        #expect(throws: ConnectionStoreError.invalidAddress) { try store.save(connection, credentials: nil) }
        link.ownLocal = "https://nas/a%20b"
        connection.link = link
        try store.save(connection, credentials: nil)
        #expect(try store.all() == [connection])
    }

    @Test func decodableInvalidConnectionsPreserveStoredBytes() throws {
        let suite = UUID().uuidString
        let defaults = UserDefaults(suiteName: suite)!
        defer { defaults.removePersistentDomain(forName: suite) }
        let keys = FakeKeychain()
        let store = ConnectionStore(defaults: defaults, keychain: keys)
        let good = ServiceConnection(kind: .sonarr, name: "Good")
        var invalidLink = good
        invalidLink.link = MachineLink(machineID: UUID(), port: 0)
        var tokenQuery = good
        tokenQuery.local = ServiceAddress(url: URL(string: "https://example.com/?token=secret")!)
        let credentials = ServiceCredentials(secret: .apiKey("existing"))
        try keys.save(credentials, for: good.id)

        for list in [[invalidLink], [tokenQuery], [good, good]] {
            let bytes = try JSONEncoder().encode(list)
            defaults.set(bytes, forKey: "connections.v1")
            #expect(throws: ConnectionStoreError.corruptStorage) { try store.all() }
            #expect(throws: ConnectionStoreError.corruptStorage) { try store.save(good, credentials: credentials) }
            #expect(throws: ConnectionStoreError.corruptStorage) { try store.delete(good.id) }
            #expect(throws: ConnectionStoreError.corruptStorage) { try store.reorder([good.id]) }
            #expect(defaults.data(forKey: "connections.v1") == bytes)
            #expect(try keys.load(for: good.id) == credentials)
        }
    }

    @Test func decodableInvalidMachinesAndDuplicateIDsPreserveStoredBytes() throws {
        let suite = UUID().uuidString
        let defaults = UserDefaults(suiteName: suite)!
        defer { defaults.removePersistentDomain(forName: suite) }
        let store = ConnectionStore(defaults: defaults, keychain: FakeKeychain())
        let good = Machine(name: "host", local: "example.com", second: nil)
        let invalid = Machine(name: "bad", local: "example.com?token=secret", second: nil)
        for list in [[invalid], [good, good]] {
            let bytes = try JSONEncoder().encode(list)
            defaults.set(bytes, forKey: "machines.v1")
            #expect(throws: ConnectionStoreError.corruptStorage) { try store.machines() }
            #expect(throws: ConnectionStoreError.corruptStorage) { try store.saveMachines([good]) }
            #expect(defaults.data(forKey: "machines.v1") == bytes)
        }
        defaults.removeObject(forKey: "machines.v1")
        #expect(throws: ConnectionStoreError.invalidAddress) { try store.saveMachines([good, good]) }
        #expect(defaults.object(forKey: "machines.v1") == nil)
    }

    @Test func concurrentStoresPreserveUpdates() throws {
        let suite = UUID().uuidString
        let defaults = UserDefaults(suiteName: suite)!
        defer { defaults.removePersistentDomain(forName: suite) }
        let stores = (0..<64).map { _ in
            ConnectionStore(defaults: UserDefaults(suiteName: suite)!, keychain: FakeKeychain())
        }
        let connections = (0..<64).map { ServiceConnection(kind: .sonarr, name: "\($0)") }
        let errors = ConcurrentErrors()
        DispatchQueue.concurrentPerform(iterations: connections.count) { index in
            do { try stores[index].save(connections[index], credentials: nil) }
            catch { errors.record(error) }
        }
        #expect(errors.isEmpty)
        #expect(Set(try stores[0].all()) == Set(connections))
    }

}

private final class ConcurrentErrors: @unchecked Sendable {
    private let lock = NSLock()
    private var errors: [any Error] = []
    func record(_ error: any Error) { lock.withLock { errors.append(error) } }
    var isEmpty: Bool { lock.withLock { errors.isEmpty } }
}
