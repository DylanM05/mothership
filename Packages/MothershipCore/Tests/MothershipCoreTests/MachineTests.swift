import Foundation
import Testing
@testable import MothershipCore

struct MachineTests {
    @Test func legacyConnectionAndIdentity() throws {
        let old = #"{"id":"00000000-0000-4000-8000-000000000009","kind":"sonarr","name":"Sonarr","local":{"url":"http://nas:8989"},"isDemo":false}"#
        var connection = try JSONDecoder().decode(ServiceConnection.self, from: Data(old.utf8))
        #expect(connection.link == nil)
        #expect(connection.cacheID == connection.id)
        #expect(connection.local?.acceptedCertificate == nil)
        let revision = UUID()
        connection.cacheRevision = revision
        let roundTrip = try JSONDecoder().decode(ServiceConnection.self, from: JSONEncoder().encode(connection))
        #expect(roundTrip == connection)
        #expect(roundTrip.cacheID == revision)
        #expect(try JSONEncoder().encode(ServiceKind.openWebUI) == Data(#""openwebui""#.utf8))
        #expect(try JSONDecoder().decode(ServiceKind.self, from: Data(#""cliproxyapi""#.utf8)) == .cliProxyAPI)
    }

    @Test func linkedConnectionRetainsStoredAddressesAndApprovals() throws {
        let machine = Machine(name: "NAS", local: "nas.local", second: nil)
        let link = MachineLink(machineID: machine.id, port: 443, usesHTTPS: true, path: "media")
        var connection = ServiceConnection(kind: .jellyfin, name: "Media", link: link)
        connection.resolve(machine)
        connection.local?.acceptedCertificate = "approved"
        let data = try JSONEncoder().encode(connection)
        var restored = try JSONDecoder().decode(ServiceConnection.self, from: data)
        restored.resolve(machine)
        #expect(restored == connection)
        #expect(restored.local?.acceptedCertificate == "approved")
    }

    @Test func resolveAndPermissions() throws {
        var machine = Machine(name: "NAS", local: "192.168.1.10", second: "nas.ts.net")
        var connection = ServiceConnection(kind: .sonarr, name: "Sonarr", link: MachineLink(machineID: machine.id, port: 8989))
        connection.resolve(machine)
        connection.local?.acceptedCertificate = "local"
        connection.second?.acceptedCertificate = "second"
        machine.local = "192.168.1.20"
        connection.resolve(machine)
        #expect(connection.local?.url.absoluteString == "http://192.168.1.20:8989")
        #expect(connection.local?.acceptedCertificate == nil)
        #expect(connection.second?.acceptedCertificate == "second")
        connection.second?.url = try #require(URL(string: "https://other.example"))
        #expect(connection.second?.acceptedCertificate == nil)
        let before = connection
        connection.resolve(Machine(name: "Other", local: "other", second: nil))
        #expect(connection == before)
    }

    @Test func overridesAndEmptyOverride() {
        var machine = Machine(name: "NAS", local: "nas", second: "old.ts.net")
        let link = MachineLink(machineID: machine.id, port: 443, usesHTTPS: true, path: " /sonarr/ ", ownLocal: "", ownSecond: "https://example.com/sonarr")
        var connection = ServiceConnection(kind: .sonarr, name: "Sonarr", link: link)
        connection.resolve(machine)
        #expect(connection.local == nil)
        #expect(connection.second?.url.absoluteString == "https://example.com/sonarr")
        machine.second = "new.ts.net"
        connection.resolve(machine)
        #expect(connection.second?.url.absoluteString == "https://example.com/sonarr")
        #expect(link.url(host: "[fd7a::1]")?.absoluteString == "https://[fd7a::1]:443/sonarr")
    }

    @Test(arguments: [
        "", "bad/host", "bad?host", "user@host", "[broken", "[nas]", "host:123",
        "host\\evil", "bad host", "bad%2Fhost", "host:8989/other"
    ])
    func rejectsMalformedHosts(host: String) {
        #expect(MachineLink(machineID: UUID(), port: 8989).url(host: host) == nil)
    }

    @Test(arguments: [
        "relative/path", "https://[nas]", "ftp://nas", "https://user@nas", "https://nas:65536", "https://nas:",
        "https://nas:999999999999999999999999", "https://nas?key=example", "https://nas/#section"
    ])
    func invalidOverrideDoesNotFallBackToMachine(_ input: String) {
        let machine = Machine(name: "NAS", local: "nas", second: nil)
        let link = MachineLink(machineID: machine.id, port: 443, ownLocal: input)
        var connection = ServiceConnection(kind: .sonarr, name: "Sonarr", link: link)
        connection.resolve(machine)
        #expect(connection.local == nil)
    }

    @Test func rejectsInvalidMutableFields() {
        var link = MachineLink(machineID: UUID(), port: -1)
        #expect(link.url(host: "nas") == nil)
        link.port = 65536
        #expect(link.url(host: "nas") == nil)
        link.port = 8989
        link.path = "relative"
        #expect(link.url(host: "nas") == nil)
    }
}
