import Foundation
import Testing
@testable import MothershipCore

private final class FakeKeychain: KeychainStoring, @unchecked Sendable {
    var items: [UUID: ServiceCredentials] = [:]
    var fail = false
    func save(_ credentials: ServiceCredentials, for id: UUID) throws {
        if fail { throw Failure.failed }
        items[id] = credentials
    }
    func load(for id: UUID) throws -> ServiceCredentials? { items[id] }
    func delete(for id: UUID) throws {
        if fail { throw Failure.failed }
        items.removeValue(forKey: id)
    }
    enum Failure: Error { case failed }
}

struct ConnectionStoreTests {
    @Test func orderedCRUDAndBinding() throws {
        let defaults = UserDefaults(suiteName: UUID().uuidString)!
        let keys = FakeKeychain()
        let store = ConnectionStore(defaults: defaults, keychain: keys)
        let a = ServiceConnection(kind: .sonarr, name: "A", local: ServiceAddress(url: URL(string: "https://example.com")!))
        let b = ServiceConnection(kind: .sonarr, name: "B")
        let credentials = ServiceCredentials(secret: .apiKey("secret-key"), customHeaders: ["Proxy": "secret-header"])
        try store.save(a, credentials: credentials)
        try store.save(b, credentials: nil)
        try store.reorder([b.id, b.id, UUID()])
        #expect(store.all() == [b, a])
        var edited = a
        edited.local = ServiceAddress(url: URL(string: "https://other.example")!)
        try store.save(edited, credentials: nil)
        #expect(try store.credentials(for: a.id) == credentials)
        #expect(try store.boundCredentials(for: a.id)?.approved?.filter(edited).local == nil)
        let bytes = try #require(defaults.data(forKey: "connections.v1"))
        let text = String(decoding: bytes, as: UTF8.self)
        #expect(!text.contains("secret-key") && !text.contains("secret-header"))
        try store.delete(a.id)
        #expect(store.all() == [b])
        #expect(try keys.load(for: a.id) == nil)
    }

    @Test func failuresPreserveExistingData() throws {
        let defaults = UserDefaults(suiteName: UUID().uuidString)!
        let keys = FakeKeychain()
        let store = ConnectionStore(defaults: defaults, keychain: keys)
        let a = ServiceConnection(kind: .sonarr, name: "A")
        try store.save(a, credentials: nil)
        keys.fail = true
        #expect(throws: (any Error).self) { try store.save(a, credentials: ServiceCredentials(secret: .apiKey("x"))) }
        #expect(throws: (any Error).self) { try store.delete(a.id) }
        #expect(store.all() == [a])
        let bad = Data("broken".utf8)
        defaults.set(bad, forKey: "connections.v1")
        #expect(throws: ConnectionStoreError.corruptStorage) { try store.save(a, credentials: nil) }
        #expect(throws: ConnectionStoreError.corruptStorage) { try store.delete(a.id) }
        #expect(throws: ConnectionStoreError.corruptStorage) { try store.reorder([]) }
        #expect(defaults.data(forKey: "connections.v1") == bad)
        defaults.set(bad, forKey: "machines.v1")
        #expect(throws: ConnectionStoreError.corruptStorage) { try store.saveMachines([]) }
        #expect(defaults.data(forKey: "machines.v1") == bad)
    }

    @Test func rejectsCredentialsInAddressesAndOverrides() throws {
        let defaults = UserDefaults(suiteName: UUID().uuidString)!
        let store = ConnectionStore(defaults: defaults, keychain: FakeKeychain())
        for address in ["https://user:password@example.com", "https://example.com/?token=secret", "https://example.com/#secret"] {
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
        #expect(store.machines() == [machine])
    }
}
