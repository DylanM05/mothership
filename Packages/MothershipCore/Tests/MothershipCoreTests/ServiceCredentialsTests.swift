import Foundation
import Testing
@testable import MothershipCore

@Suite struct ServiceCredentialsTests {
    private let address = ServiceAddress(url: URL(string: "https://nas.example")!)
    private let other = ServiceAddress(url: URL(string: "https://remote.example")!)

    @Test func codingPreservesCredentialsAndLegacyRecords() throws {
        var credentials = ServiceCredentials(secret: .password(user: "test-user", password: "test-password"),
                                             customHeaders: ["Authorization": "Bearer proxy-token"])
        credentials.approved = ApprovedDestinations(ServiceConnection(kind: .sonarr, name: "Test", local: address))
        let data = try JSONEncoder().encode(credentials)
        #expect(try JSONDecoder().decode(ServiceCredentials.self, from: data) == credentials)
        let legacy = Data(#"{"secret":{"apiKey":{"_0":"test-key"}},"customHeaders":{}}"#.utf8)
        let decoded = try JSONDecoder().decode(ServiceCredentials.self, from: legacy)
        #expect(decoded.secret == .apiKey("test-key"))
        #expect(decoded.approved == nil)
    }

    @Test func proxyHeadersAllowIndependentAuthorization() {
        let credentials = ServiceCredentials(secret: .apiKey("test-key"),
                                             customHeaders: ["Authorization": "Bearer proxy-token", "X_Proxy": "value"])
        #expect(credentials.hasValidProxyHeaders)
    }

    @Test(arguments: ["Host", "CONTENT-LENGTH", "Transfer-Encoding", "Connection", "Cookie", "Set-Cookie",
                      "X-Api-Key", "X-Plex-Token", "X-Emby-Token", "X-Transmission-Session-Id", "X-Ftl-Sid",
                      "", "Bad Header", "X:Bad", "é"])
    func rejectsReservedOrInvalidNames(name: String) {
        #expect(!ServiceCredentials(secret: .apiKey("test-key"), customHeaders: [name: "value"]).hasValidProxyHeaders)
    }

    @Test func rejectsDuplicateNamesControlsAndReusedCredentials() {
        let key = ServiceSecret.apiKey("test-key")
        for headers in [["X-Test": "a", "x-test": "b"], ["X-Test": "line\nbreak"],
                        ["X-Test": "test-key"], ["Authorization": "Bearer test-key"]] {
            #expect(!ServiceCredentials(secret: key, customHeaders: headers).hasValidProxyHeaders)
        }
        let password = ServiceSecret.password(user: "test-user", password: "test-password")
        for value in ["test-password", "Basic " + Data("test-user:test-password".utf8).base64EncodedString()] {
            #expect(!ServiceCredentials(secret: password, customHeaders: ["Authorization": value]).hasValidProxyHeaders)
        }
    }

    @Test(arguments: [" pass ", "pass", "Bearer pass"])
    func rejectsReusedPaddedPassword(_ value: String) {
        let secret = ServiceSecret.password(user: "user", password: " pass ")
        let credentials = ServiceCredentials(secret: secret, customHeaders: ["Authorization": value])
        #expect(!credentials.hasValidProxyHeaders)
    }

    @Test func rejectsServiceTokensInProxyAuthorization() {
        let basic = Data(":test-key".utf8).base64EncodedString()
        for value in ["bearer  test-key ", "Token test-key", "Basic \(basic)", basic] {
            let credentials = ServiceCredentials(secret: .apiKey("test-key"), customHeaders: ["Authorization": value])
            #expect(!credentials.hasValidProxyHeaders)
        }
    }

    @Test func printingAndReflectionHideSecrets() {
        let credentials = ServiceCredentials(secret: .apiKey("test-key"), customHeaders: ["X-Proxy": "proxy-token"])
        var dumped = ""
        dump(credentials, to: &dumped)
        for text in ["\(credentials)", String(reflecting: credentials), "\(credentials.secret)",
                     String(reflecting: credentials.secret), dumped] {
            #expect(!text.contains("test-key") && !text.contains("proxy-token"))
        }
        #expect(Mirror(reflecting: credentials).children.isEmpty)
        #expect(Mirror(reflecting: credentials.secret).children.isEmpty)
    }

    @Test func redactsSecretsAndEncodedCredentials() {
        let credentials = ServiceCredentials(secret: .password(user: "test-user", password: "test-password"),
                                             customHeaders: ["X-Proxy": "proxy-token"])
        let encoded = Data("test-user:test-password".utf8).base64EncodedString()
        #expect(credentials.redact("test-user test-password proxy-token \(encoded)") == "••• ••• ••• •••")
        let key = ServiceCredentials(secret: .apiKey("test-key"))
        let encodedKey = Data(":test-key".utf8).base64EncodedString()
        #expect(key.redact("test-key \(encodedKey)") == "••• •••")
    }

    @Test func redactsProxyTokensWithoutTheirScheme() {
        let credentials = ServiceCredentials(secret: .apiKey(""), customHeaders: [
            "aUtHoRiZaTiOn": "Bearer proxy-token", "Proxy-Authorization": "Basic  proxy-basic"
        ])
        #expect(credentials.redact("proxy-token proxy-basic") == "••• •••")
    }

    @Test func redactsOverlappingMatchesInOriginalText() {
        let credentials = ServiceCredentials(secret: .apiKey("ABCDE"), customHeaders: ["X-Proxy": "CDEFGH"])
        #expect(credentials.redact("before ABCDEFGH after") == "before ••• after")
        let repeated = ServiceCredentials(secret: .apiKey("aba"))
        #expect(repeated.redact("ababa") == "•••")
        #expect(repeated.redact("abaaba") == "••••••")
    }

    @Test func redactsCanonicalUnicodeAndIgnoresEmptyValues() {
        let credentials = ServiceCredentials(secret: .password(user: "", password: "café"),
                                             customHeaders: ["X-Empty": ""])
        #expect(credentials.redact("🙂 cafe\u{301} café 終") == "🙂 ••• ••• 終")
        #expect(credentials.redact("untouched 🙂") == "untouched 🙂")
    }

    @Test func filtersChangedDestinationsAndKinds() {
        let connection = ServiceConnection(kind: .sonarr, name: "Test", local: address, second: other)
        let approved = ApprovedDestinations(connection)
        #expect(approved.filter(connection) == connection)
        var changed = connection
        changed.local = other
        #expect(approved.filter(changed).local == nil)
        #expect(approved.filter(changed).second == other)
        changed = connection
        changed.second?.acceptedCertificate = "new-certificate"
        #expect(approved.filter(changed).local == address)
        #expect(approved.filter(changed).second == nil)
        let differentKind = ServiceConnection(kind: .radarr, name: "Test", local: address, second: other)
        #expect(approved.filter(differentKind).local == nil && approved.filter(differentKind).second == nil)
    }
}
