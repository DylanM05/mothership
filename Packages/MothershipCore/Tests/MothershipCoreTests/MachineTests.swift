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

    @Test(arguments: [
        ("  https://Sonarr.Example.com:8989/sonarr/series/show?apikey=example#top  ", "sonarr.example.com"),
        ("http://nas.local:8989/settings/general", "nas.local"),
        ("[FD7A::1]:8989", "[fd7a::1]"),
        ("http://[::1]:65535/sonarr?foo=bar", "[::1]"),
        ("192.168.1.10:8989/", "192.168.1.10")
    ])
    func extractsHostFromPastedAddress(input: String, expected: String) throws {
        #expect(try Machine.host(from: input) == expected)
    }

    @Test(arguments: [
        ("", AddressProblem.empty),
        ("   ", .empty),
        ("ftp://nas.local", .unsupportedScheme),
        ("http://user:pw@nas.local:8989", .containsPassword),
        ("https://user@nas.ts.net", .containsPassword),
        ("nas.local:99999", .invalid),
        ("nas.local:", .invalid),
        ("http://[abc]", .invalid),
        ("my server", .invalid)
    ])
    func hostRejectsInvalidInput(input: String, problem: AddressProblem) {
        #expect(throws: problem) { try Machine.host(from: input) }
    }

    @Test func formModelTrimsDefaultsAndRequiresAtLeastOneHost() throws {
        var localOnly = MachineFormModel()
        localOnly.name = "  Home NAS  "
        localOnly.local = "  https://nas.local:8989/sonarr/series/show?apikey=example  "
        localOnly.second = "   "
        let savedLocal = try localOnly.save()
        #expect(savedLocal.id == localOnly.id)
        #expect(savedLocal.name == "Home NAS")
        #expect(savedLocal.local == "nas.local")
        #expect(savedLocal.second == nil)

        var remoteFallback = MachineFormModel()
        remoteFallback.name = "   "
        remoteFallback.local = ""
        remoteFallback.second = "  https://NAS.ts.net:8989/sonarr?apikey=example#frag  "
        let savedRemote = try remoteFallback.save()
        #expect(savedRemote.name == "nas.ts.net")
        #expect(savedRemote.local == nil)
        #expect(savedRemote.second == "nas.ts.net")

        var blankNameBoth = MachineFormModel()
        blankNameBoth.local = "192.168.1.10:8989"
        blankNameBoth.second = "nas.ts.net"
        let savedBoth = try blankNameBoth.save()
        #expect(savedBoth.name == "192.168.1.10")
        #expect(savedBoth.local == "192.168.1.10")
        #expect(savedBoth.second == "nas.ts.net")

        var empty = MachineFormModel()
        empty.name = "Unused"
        empty.local = "   "
        empty.second = ""
        #expect(throws: AddressProblem.empty) { try empty.save() }
    }

    @Test(arguments: [
        ("nas.local", "nas.ts.net:99999", AddressProblem.invalid),
        ("ftp://nas.local", "nas.ts.net", .unsupportedScheme),
        ("http://user:pw@nas.local:8989", "nas.ts.net", .containsPassword),
        ("nas.local", "https://user@nas.ts.net", .containsPassword)
    ])
    func invalidSlotBlocksSaveEvenWhenOtherSlotIsValid(local: String, second: String, problem: AddressProblem) {
        var form = MachineFormModel()
        form.name = "NAS"
        form.local = local
        form.second = second
        #expect(throws: problem) { try form.save() }
    }

    @Test func editPreservesUUIDAndClearsBlankedSlot() throws {
        let original = Machine(name: "NAS", local: "nas.local", second: "nas.ts.net")
        var form = MachineFormModel(machine: original)
        form.name = "  Primary NAS  "
        form.local = "  [FD7A::1]:8989/sonarr?apikey=example  "
        form.second = "   "

        let updated = try form.save()
        #expect(updated.id == original.id)
        #expect(updated.name == "Primary NAS")
        #expect(updated.local == "[fd7a::1]")
        #expect(updated.second == nil)
        #expect(original.local == "nas.local")
        #expect(original.second == "nas.ts.net")
    }

    @Test func throwingInitMatchesStorageInitAndCodable() throws {
        let id = UUID()
        let parsed = try Machine(
            id: id,
            name: "  Sonarr Box  ",
            localInput: "https://sonarr.example.com:8989/sonarr/series/show?apikey=example",
            secondInput: "   "
        )
        let stored = Machine(id: id, name: "Sonarr Box", local: "sonarr.example.com", second: nil)
        #expect(parsed == stored)

        let roundTrip = try JSONDecoder().decode(Machine.self, from: JSONEncoder().encode(parsed))
        #expect(roundTrip == stored)
    }

    @Test func validatedMachineIntegratesWithLinkedURLsAndOverrides() throws {
        var form = MachineFormModel()
        form.local = "https://nas.local:8989/sonarr/series/show?apikey=example"
        form.second = "[FD7A::1]:8989/ignored"
        let machine = try form.save()

        let link = MachineLink(machineID: machine.id, port: 8989, usesHTTPS: false, path: "sonarr")
        var connection = ServiceConnection(kind: .sonarr, name: "Sonarr", link: link)
        connection.resolve(machine)
        #expect(connection.local?.url.absoluteString == "http://nas.local:8989/sonarr")
        #expect(connection.second?.url.absoluteString == "http://[fd7a::1]:8989/sonarr")

        let overrideLink = MachineLink(
            machineID: machine.id,
            port: 8989,
            usesHTTPS: true,
            path: "sonarr",
            ownLocal: "",
            ownSecond: "https://example.com/sonarr"
        )
        var overridden = ServiceConnection(kind: .sonarr, name: "Sonarr", link: overrideLink)
        overridden.resolve(machine)
        #expect(overridden.local == nil)
        #expect(overridden.second?.url.absoluteString == "https://example.com/sonarr")
    }
}
