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
        ("  https://Sonarr.Example.com:8989/sonarr/series/show?tab=history#top  ", "sonarr.example.com"),
        ("[FD7A::1]:8989", "[fd7a::1]"),
        ("192.168.1.10:8989/settings", "192.168.1.10")
    ])
    func extractsHostFromPastedAddress(input: String, expected: String) throws {
        #expect(try Machine.host(from: input) == expected)
    }

    @Test func throwingInitTrimsDefaultsAndRequiresAtLeastOneHost() throws {
        let localOnly = try Machine(
            name: "  Home NAS  ",
            localInput: "  https://nas.local:8989/sonarr/series/show?tab=history  ",
            secondInput: "   "
        )
        #expect(localOnly.name == "Home NAS")
        #expect(localOnly.local == "nas.local")
        #expect(localOnly.second == nil)

        let remoteFallback = try Machine(
            name: "   ",
            localInput: "",
            secondInput: "  https://NAS.ts.net:8989/sonarr?tab=history#frag  "
        )
        #expect(remoteFallback.name == "nas.ts.net")
        #expect(remoteFallback.local == nil)
        #expect(remoteFallback.second == "nas.ts.net")

        let blankNameBoth = try Machine(
            localInput: "192.168.1.10:8989",
            secondInput: "nas.ts.net"
        )
        #expect(blankNameBoth.name == "192.168.1.10")
        #expect(blankNameBoth.local == "192.168.1.10")
        #expect(blankNameBoth.second == "nas.ts.net")

        #expect(throws: AddressProblem.empty) {
            try Machine(name: "Unused", localInput: "   ", secondInput: "")
        }
    }

    @Test(arguments: [
        ("nas.local", "nas.ts.net:99999", AddressProblem.invalid),
        ("ftp://nas.local", "nas.ts.net", .unsupportedScheme),
        ("http://user:pw@nas.local:8989", "nas.ts.net", .containsPassword),
        ("nas.local", "https://user@nas.ts.net", .containsPassword)
    ])
    func invalidSlotBlocksInitEvenWhenOtherSlotIsValid(local: String, second: String, problem: AddressProblem) {
        #expect(throws: problem) {
            try Machine(name: "NAS", localInput: local, secondInput: second)
        }
    }

    @Test func editPreservesOriginalIDAndClearsBlankedSlot() throws {
        let original = Machine(name: "NAS", local: "nas.local", second: "nas.ts.net")
        let updated = try Machine(
            id: original.id,
            name: "  Primary NAS  ",
            localInput: "  [FD7A::1]:8989/sonarr?tab=history  ",
            secondInput: "   "
        )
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
            localInput: "https://sonarr.example.com:8989/sonarr/series/show?tab=history",
            secondInput: "   "
        )
        let stored = Machine(id: id, name: "Sonarr Box", local: "sonarr.example.com", second: nil)
        #expect(parsed == stored)

        let roundTrip = try JSONDecoder().decode(Machine.self, from: JSONEncoder().encode(parsed))
        #expect(roundTrip == stored)
    }

    @Test func validatedMachineIntegratesWithLinkedURLsAndOverrides() throws {
        let machine = try Machine(
            localInput: "https://nas.local:8989/sonarr/series/show?tab=history",
            secondInput: "[FD7A::1]:8989/ignored"
        )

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

    @Test(arguments: [("1", 1), (" 8989 ", 8989), ("65535", 65535)])
    func validatedLinkAcceptsPortBoundaries(input: String, expected: Int) throws {
        let link = try MachineLink(machineID: UUID(), portInput: input)
        #expect(link.port == expected)
    }

    @Test(arguments: ["", "   ", "0", "-1", "65536", "70000", "999999999999999999999999", "abc", "+8989", "8989a"])
    func validatedLinkRejectsInvalidPorts(input: String) {
        #expect(throws: AddressProblem.invalid) {
            try MachineLink(machineID: UUID(), portInput: input)
        }
    }

    @Test func validatedLinkNormalizesDecodedPaths() throws {
        let id = UUID()
        #expect(try MachineLink(machineID: id, portInput: "8989", path: "").path == "")
        #expect(try MachineLink(machineID: id, portInput: "8989", path: "   ").path == "")
        #expect(try MachineLink(machineID: id, portInput: "8989", path: "/").path == "")
        #expect(try MachineLink(machineID: id, portInput: "8989", path: " /sonarr/ ").path == "/sonarr")
        #expect(try MachineLink(machineID: id, portInput: "8989", path: "sonarr.v4").path == "/sonarr.v4")

        let spaced = try MachineLink(machineID: id, portInput: "8989", path: " /my sonarr/ ")
        #expect(spaced.path == "/my sonarr")
        #expect(spaced.url(host: "nas.local")?.absoluteString == "http://nas.local:8989/my%20sonarr")

        let percent = try MachineLink(machineID: id, portInput: "8989", path: " /sonarr%20app/ ")
        #expect(percent.path == "/sonarr%20app")
        #expect(percent.url(host: "nas.local")?.absoluteString == "http://nas.local:8989/sonarr%2520app")

        let machine = Machine(id: id, name: "NAS", local: "nas.local", second: nil)
        for input in ["", "   ", "/", " /sonarr/ ", "sonarr.v4", " /my sonarr/ ", " /sonarr%20app/ "] {
            let link = try MachineLink(machineID: id, portInput: "8989", path: input)
            let reopened = MachineLink(machineID: id, port: link.port, usesHTTPS: link.usesHTTPS, path: link.path)
            #expect(reopened.path == link.path)
            let originalURL = try #require(link.url(host: "nas.local"))
            #expect(reopened.url(host: "nas.local") == originalURL)

            var connection = ServiceConnection(kind: .sonarr, name: "Sonarr", link: link)
            connection.resolve(machine)
            var restored = try JSONDecoder().decode(ServiceConnection.self, from: JSONEncoder().encode(connection))
            restored.link = reopened
            restored.resolve(machine)
            #expect(restored.local?.url == originalURL)
        }
    }

    @Test(arguments: [
        "http://evil.example/sonarr",
        "https://evil.example",
        "//evil.example/sonarr",
        "/sonarr /",
        "\u{0301}z",
        "/\u{0301}z",
        "//\u{0301}z",
        "/x://\u{0301}z",
        "/sonarr?apikey=example",
        "/sonarr?\u{FE0F}apikey=example",
        "/sonarr#section",
        "/sonarr@evil.example",
        "/sonarr\\admin",
        ".",
        "..",
        "/sonarr/./api",
        "/sonarr/../admin",
        "/sonarr/. /",
        "/sonarr/.. /",
        "/sonarr/../\u{FE0F}admin",
        "/sonarr/../\u{0301}admin",
        "/sonarr/./\u{0301}admin",
        "/sonarr\nadmin"
    ])
    func validatedLinkRejectsUnsafePaths(path: String) {
        #expect(throws: AddressProblem.invalid) {
            try MachineLink(machineID: UUID(), portInput: "8989", path: path)
        }
    }

    @Test func validatedLinkHandlesInheritanceDisablingAndPortInference() throws {
        let machineID = UUID()
        let inherited = try MachineLink(machineID: machineID, portInput: "8989", ownLocal: nil, ownSecond: nil)
        #expect(inherited.ownLocal == nil)
        #expect(inherited.ownSecond == nil)

        let disabled = try MachineLink(machineID: machineID, portInput: "8989", ownLocal: "", ownSecond: "   ")
        #expect(disabled.ownLocal == "")
        #expect(disabled.ownSecond == "")

        let bareLocal = try MachineLink(
            machineID: machineID,
            portInput: "8989",
            ownLocal: "192.168.1.55",
            ownSecond: "nas.tail1.ts.net"
        )
        #expect(bareLocal.ownLocal == "http://192.168.1.55:8989")
        #expect(bareLocal.ownSecond == "http://nas.tail1.ts.net:8989")

        let bareIPv6 = try MachineLink(
            machineID: machineID,
            portInput: "8989",
            ownLocal: "[FD7A::1]",
            ownSecond: "sonarr.example.com/sonarr"
        )
        #expect(bareIPv6.ownLocal == "http://[fd7a::1]:8989")
        #expect(bareIPv6.ownSecond == "https://sonarr.example.com/sonarr")

        let explicitSchemeAndPort = try MachineLink(
            machineID: machineID,
            portInput: "8989",
            ownLocal: "http://192.168.1.55",
            ownSecond: "https://sonarr.example.com:9443/sonarr"
        )
        #expect(explicitSchemeAndPort.ownLocal == "http://192.168.1.55")
        #expect(explicitSchemeAndPort.ownSecond == "https://sonarr.example.com:9443/sonarr")

        let explicitBarePort = try MachineLink(
            machineID: machineID,
            portInput: "8989",
            ownLocal: "192.168.1.55:9000",
            ownSecond: "sonarr.example.com:9000/sonarr"
        )
        #expect(explicitBarePort.ownLocal == "http://192.168.1.55:9000")
        #expect(explicitBarePort.ownSecond == "https://sonarr.example.com:9000/sonarr")

        let strippedQueryAndFragment = try MachineLink(
            machineID: machineID,
            portInput: "8989",
            ownLocal: "nas.local/sonarr?next=https://example.com",
            ownSecond: "https://sonarr.example.com/sonarr?apikey=example#section"
        )
        #expect(strippedQueryAndFragment.ownLocal == "http://nas.local:8989/sonarr")
        #expect(strippedQueryAndFragment.ownSecond == "https://sonarr.example.com/sonarr")
    }

    @Test(arguments: [
        ("http://user:pw@192.168.1.55:8989", AddressProblem.containsPassword),
        ("https://user@sonarr.example.com/sonarr", .containsPassword),
        ("ftp://nas.local", .unsupportedScheme),
        ("192.168.1.55:99999", .invalid),
        ("https://sonarr.example.com/bad%2", .invalid),
        ("sonarr.example.com/sonarr\\admin", .invalid),
        ("nas.local/base/../other", .invalid),
        ("https://example.com/%2e%2e/other", .invalid)
    ])
    func validatedLinkRejectsInvalidOverridesInBothSlots(override: String, problem: AddressProblem) {
        let machineID = UUID()
        #expect(throws: problem) {
            try MachineLink(machineID: machineID, portInput: "8989", ownLocal: override, ownSecond: nil)
        }
        #expect(throws: problem) {
            try MachineLink(machineID: machineID, portInput: "8989", ownLocal: nil, ownSecond: override)
        }
    }

    @Test func validatedLinkResolvesSonarrAndClearsTrustWhenDestinationChanges() throws {
        let machine = Machine(name: "NAS", local: "192.168.1.10", second: "nas.tail1.ts.net")
        let link = try MachineLink(
            machineID: machine.id,
            portInput: "8989",
            usesHTTPS: false,
            path: " /sonarr/ ",
            ownLocal: nil,
            ownSecond: "sonarr.example.com/sonarr"
        )
        let stored = MachineLink(
            machineID: machine.id,
            port: 8989,
            usesHTTPS: false,
            path: "/sonarr",
            ownLocal: nil,
            ownSecond: "https://sonarr.example.com/sonarr"
        )
        #expect(link == stored)
        #expect(try JSONDecoder().decode(MachineLink.self, from: JSONEncoder().encode(link)) == stored)

        var connection = ServiceConnection(kind: .sonarr, name: "Sonarr", link: link)
        connection.resolve(machine)
        #expect(connection.local?.url.absoluteString == "http://192.168.1.10:8989/sonarr")
        #expect(connection.second?.url.absoluteString == "https://sonarr.example.com/sonarr")
        connection.local?.acceptedCertificate = "local-cert"
        connection.second?.acceptedCertificate = "second-cert"

        connection.link = try MachineLink(
            machineID: machine.id,
            portInput: "9000",
            usesHTTPS: false,
            path: " /sonarr/ ",
            ownLocal: nil,
            ownSecond: "sonarr.example.com/sonarr"
        )
        connection.resolve(machine)
        #expect(connection.local?.url.absoluteString == "http://192.168.1.10:9000/sonarr")
        #expect(connection.local?.acceptedCertificate == nil)
        #expect(connection.second?.url.absoluteString == "https://sonarr.example.com/sonarr")
        #expect(connection.second?.acceptedCertificate == "second-cert")

        connection.local?.acceptedCertificate = "new-local-cert"
        connection.link = try MachineLink(
            machineID: machine.id,
            portInput: "9000",
            usesHTTPS: false,
            path: " /sonarr/ ",
            ownLocal: nil,
            ownSecond: nil
        )
        connection.resolve(machine)
        #expect(connection.local?.acceptedCertificate == "new-local-cert")
        #expect(connection.second?.url.absoluteString == "http://nas.tail1.ts.net:9000/sonarr")
        #expect(connection.second?.acceptedCertificate == nil)
    }

    @Test func previewResolvesBothSlotsAndMatchesConnectionResolution() throws {
        let machine = try Machine(
            localInput: "https://192.168.1.10:8989/sonarr/series",
            secondInput: "nas.tail1.ts.net:8989/settings"
        )
        let link = try MachineLink(
            machineID: machine.id,
            portInput: "8989",
            usesHTTPS: false,
            path: " /sonarr/ "
        )
        let preview = try #require(link.resolved(for: machine))
        #expect(preview.hasAddress)
        #expect(preview.local?.absoluteString == "http://192.168.1.10:8989/sonarr")
        #expect(preview.second?.absoluteString == "http://nas.tail1.ts.net:8989/sonarr")

        #expect(AddressSafety.classify(try #require(preview.local)) == .homeNetwork)
        #expect(AddressSafety.classify(try #require(preview.second)) == .tailscale)

        var connection = ServiceConnection(kind: .sonarr, name: "Sonarr", link: link)
        connection.resolve(machine)
        #expect(preview.local == connection.local?.url)
        #expect(preview.second == connection.second?.url)

        let otherMachine = Machine(name: "Other", local: "192.168.1.20", second: nil)
        #expect(link.resolved(for: otherMachine) == nil)
    }

    @Test func previewSupportsOverrideDisableResetAndSafetyWarnings() throws {
        let machine = try Machine(
            localInput: "192.168.1.10",
            secondInput: "nas.tail1.ts.net"
        )

        // Override local to plain public HTTP and remote to HTTPS.
        let overridden = try MachineLink(
            machineID: machine.id,
            portInput: "8989",
            usesHTTPS: false,
            path: "/sonarr",
            ownLocal: "http://sonarr.example.com:8989/sonarr",
            ownSecond: "sonarr.example.com/sonarr"
        )
        let overriddenPreview = try #require(overridden.resolved(for: machine))
        #expect(overriddenPreview.hasAddress)
        #expect(overriddenPreview.local?.absoluteString == "http://sonarr.example.com:8989/sonarr")
        #expect(overriddenPreview.second?.absoluteString == "https://sonarr.example.com/sonarr")
        #expect(AddressSafety.classify(try #require(overriddenPreview.local)) == .publicPlain)
        #expect(AddressSafety.classify(try #require(overriddenPreview.second)) == .encrypted)

        // Disable local slot with blank override; remote stays inherited.
        let localDisabled = try MachineLink(
            machineID: machine.id,
            portInput: "8989",
            usesHTTPS: true,
            path: "sonarr",
            ownLocal: "   ",
            ownSecond: nil
        )
        let localDisabledPreview = try #require(localDisabled.resolved(for: machine))
        #expect(localDisabledPreview.hasAddress)
        #expect(localDisabledPreview.local == nil)
        #expect(localDisabledPreview.second?.absoluteString == "https://nas.tail1.ts.net:8989/sonarr")
        #expect(AddressSafety.classify(try #require(localDisabledPreview.second)) == .encrypted)

        // Disable both slots: no resolved address remains.
        let bothDisabled = try MachineLink(
            machineID: machine.id,
            portInput: "8989",
            usesHTTPS: false,
            path: "",
            ownLocal: "",
            ownSecond: "   "
        )
        let bothDisabledPreview = try #require(bothDisabled.resolved(for: machine))
        #expect(!bothDisabledPreview.hasAddress)
        #expect(bothDisabledPreview.local == nil)
        #expect(bothDisabledPreview.second == nil)

        // Reset both overrides to nil: both inherit from the machine again.
        let reset = try MachineLink(
            machineID: machine.id,
            portInput: "8989",
            usesHTTPS: false,
            path: "",
            ownLocal: nil,
            ownSecond: nil
        )
        let resetPreview = try #require(reset.resolved(for: machine))
        #expect(resetPreview.hasAddress)
        #expect(resetPreview.local?.absoluteString == "http://192.168.1.10:8989")
        #expect(resetPreview.second?.absoluteString == "http://nas.tail1.ts.net:8989")
    }

    @Test func previewRejectsInvalidMachineAndLinkInputs() {
        #expect(throws: AddressProblem.empty) {
            try Machine(localInput: "   ", secondInput: "")
        }
        #expect(throws: AddressProblem.containsPassword) {
            try Machine(localInput: "http://user:pass@192.168.1.10:8989", secondInput: "")
        }
        #expect(throws: AddressProblem.unsupportedScheme) {
            try Machine(localInput: "ftp://192.168.1.10", secondInput: "")
        }
        #expect(throws: AddressProblem.invalid) {
            try MachineLink(machineID: UUID(), portInput: "0")
        }
        #expect(throws: AddressProblem.invalid) {
            try MachineLink(machineID: UUID(), portInput: "8989", path: "/sonarr/../admin")
        }
        #expect(throws: AddressProblem.containsPassword) {
            try MachineLink(machineID: UUID(), portInput: "8989", ownLocal: "https://user:pass@sonarr.example.com")
        }
        #expect(throws: AddressProblem.invalid) {
            try MachineLink(machineID: UUID(), portInput: "8989", ownSecond: "sonarr.example.com:70000")
        }
    }

    @Test func formEvaluationFastPathAndBlankOverrides() throws {
        let id = UUID()
        let valid = MachineLinkFormEvaluation.evaluate(
            machineID: id,
            localHost: "192.168.1.10",
            remoteHost: "nas.tail1.ts.net",
            portInput: "8989",
            usesHTTPS: false,
            basePath: " /sonarr/ ",
            localOverride: nil,
            remoteOverride: "sonarr.example.com/sonarr"
        )
        #expect(!valid.localHostEmpty)
        #expect(!valid.remoteHostEmpty)
        #expect(!valid.missingMachineHost)
        #expect(valid.localHostProblem == nil)
        #expect(valid.remoteHostProblem == nil)
        #expect(valid.portProblem == nil)
        #expect(valid.pathProblem == nil)
        #expect(valid.localOverrideProblem == nil)
        #expect(valid.remoteOverrideProblem == nil)
        #expect(!valid.hasFieldProblems)
        #expect(!valid.missingResolvedAddress)
        #expect(valid.preview?.local?.absoluteString == "http://192.168.1.10:8989/sonarr")
        #expect(valid.preview?.second?.absoluteString == "https://sonarr.example.com/sonarr")

        let disabled = MachineLinkFormEvaluation.evaluate(
            machineID: id,
            localHost: "192.168.1.10",
            remoteHost: "",
            portInput: "8989",
            usesHTTPS: false,
            basePath: "",
            localOverride: "   ",
            remoteOverride: ""
        )
        #expect(disabled.remoteHostEmpty)
        #expect(!disabled.missingMachineHost)
        #expect(disabled.localOverrideProblem == nil)
        #expect(disabled.remoteOverrideProblem == nil)
        #expect(disabled.preview == MachineLinkPreview(local: nil, second: nil))
        #expect(disabled.missingResolvedAddress)
    }

    @Test func formEvaluationDiagnosesFieldSpecificErrors() {
        let id = UUID()
        let missingHost = MachineLinkFormEvaluation.evaluate(
            machineID: id,
            localHost: "   ",
            remoteHost: "",
            portInput: "8989",
            usesHTTPS: false,
            basePath: "",
            localOverride: nil,
            remoteOverride: nil
        )
        #expect(missingHost.localHostEmpty)
        #expect(missingHost.remoteHostEmpty)
        #expect(missingHost.missingMachineHost)
        #expect(missingHost.localHostProblem == nil)
        #expect(missingHost.remoteHostProblem == nil)
        #expect(!missingHost.hasFieldProblems)
        #expect(missingHost.preview == nil)
        #expect(!missingHost.missingResolvedAddress)

        let fieldErrors = MachineLinkFormEvaluation.evaluate(
            machineID: id,
            localHost: "http://user:pass@192.168.1.10",
            remoteHost: "ftp://nas.tail1.ts.net",
            portInput: "8989",
            usesHTTPS: false,
            basePath: "/sonarr/../admin",
            localOverride: "https://user@sonarr.example.com",
            remoteOverride: "sonarr.example.com:70000"
        )
        #expect(fieldErrors.localHostProblem == .containsPassword)
        #expect(fieldErrors.remoteHostProblem == .unsupportedScheme)
        #expect(fieldErrors.portProblem == nil)
        #expect(fieldErrors.pathProblem == .invalid)
        #expect(fieldErrors.localOverrideProblem == .containsPassword)
        #expect(fieldErrors.remoteOverrideProblem == .invalid)
        #expect(fieldErrors.hasFieldProblems)
        #expect(fieldErrors.preview == nil)
        #expect(!fieldErrors.missingResolvedAddress)

        let badPort = MachineLinkFormEvaluation.evaluate(
            machineID: id,
            localHost: "192.168.1.10",
            remoteHost: "",
            portInput: "0",
            usesHTTPS: false,
            basePath: "/sonarr/../admin",
            localOverride: "sonarr.example.com:70000",
            remoteOverride: "https://user@sonarr.example.com"
        )
        #expect(badPort.portProblem == .invalid)
        #expect(badPort.pathProblem == .invalid)
        #expect(badPort.localOverrideProblem == .invalid)
        #expect(badPort.remoteOverrideProblem == .containsPassword)
        #expect(badPort.hasFieldProblems)
        #expect(badPort.preview == nil)
        #expect(!badPort.missingResolvedAddress)
    }

    @Test func formEvaluationWithholdsBothURLsUntilFieldsAreFixed() {
        let id = UUID()

        func evaluate(port: String, remoteOverride: String) -> MachineLinkFormEvaluation {
            MachineLinkFormEvaluation.evaluate(
                machineID: id,
                localHost: "192.168.1.10",
                remoteHost: "",
                portInput: port,
                usesHTTPS: false,
                basePath: "/sonarr",
                localOverride: "192.168.1.55/sonarr",
                remoteOverride: remoteOverride
            )
        }

        let invalidPort = evaluate(port: "0", remoteOverride: "ftp://sonarr.example.com")
        #expect(invalidPort.portProblem == .invalid)
        #expect(invalidPort.pathProblem == nil)
        #expect(invalidPort.localOverrideProblem == nil)
        #expect(invalidPort.remoteOverrideProblem == .unsupportedScheme)
        #expect(invalidPort.preview == nil)

        let invalidRemote = evaluate(port: "8989", remoteOverride: "ftp://sonarr.example.com")
        #expect(invalidRemote.portProblem == nil)
        #expect(invalidRemote.localOverrideProblem == nil)
        #expect(invalidRemote.remoteOverrideProblem == .unsupportedScheme)
        #expect(invalidRemote.hasFieldProblems)
        #expect(invalidRemote.preview == nil)
        #expect(!invalidRemote.missingResolvedAddress)

        let recovered = evaluate(port: "8989", remoteOverride: "sonarr.example.com/sonarr")
        #expect(!recovered.hasFieldProblems)
        #expect(!recovered.missingResolvedAddress)
        #expect(recovered.preview?.local?.absoluteString == "http://192.168.1.55:8989/sonarr")
        #expect(recovered.preview?.second?.absoluteString == "https://sonarr.example.com/sonarr")
    }
}
