import Foundation
import Testing
@testable import MothershipCore

@Suite struct SonarrKeyEntryTests {
    private let scanKey = "0123456789abcdef0123456789abcdef"
    private let savedKey = "saved-example-key"

    @Test func manualEntryTrimsAndPreservesCompatibleKeys() throws {
        let key = "Example-OIlB_+="
        let credentials = try SonarrKeyEntry.manual(" \t\(key)\r\n")
        #expect(credentials.secret == .apiKey(key))
        #expect(credentials.approved == nil)
    }

    @Test(arguments: [" \t\n", "a b", "a\tb", "a\r\nb", "a\0b", "\u{1F}abc", "ab\u{7F}",
                      "a\u{00A0}b", "a\u{200B}b", "café", "a\u{301}"])
    func rejectsUnsafeManualEntry(_ input: String) {
        let saved = ServiceCredentials(secret: .apiKey(savedKey))
        #expect(throws: SonarrKeyEntryError.invalidKey) { try SonarrKeyEntry.manual(input, editing: saved) }
    }

    @Test func emptyEditNeedsExplicitValidAPIKey() throws {
        #expect(throws: SonarrKeyEntryError.missingKey) { try SonarrKeyEntry.manual("") }
        for secret in [ServiceSecret.password(user: "example-user", password: "example-password"), .apiKey("")] {
            #expect(throws: SonarrKeyEntryError.missingKey) {
                try SonarrKeyEntry.manual("", editing: ServiceCredentials(secret: secret))
            }
        }
        for key in ["example key", " example-key", "\n"] {
            #expect(throws: SonarrKeyEntryError.invalidKey) {
                try SonarrKeyEntry.manual("", editing: ServiceCredentials(secret: .apiKey(key)))
            }
        }

        var saved = ServiceCredentials(secret: .apiKey(savedKey), customHeaders: ["X-Proxy": "saved-proxy"])
        let address = ServiceAddress(url: URL(string: "https://sonarr.example")!)
        saved.approved = ApprovedDestinations(ServiceConnection(kind: .sonarr, name: "Example", local: address))

        let kept = try SonarrKeyEntry.manual("", editing: saved)
        #expect(kept.secret == .apiKey(savedKey))
        #expect(kept.approved == nil)
        #expect(kept.customHeaders.isEmpty)

        let headers = ["Authorization": "Bearer current-example-proxy"]
        let replaced = try SonarrKeyEntry.manual("new-example-key", editing: saved, customHeaders: headers)
        #expect(replaced.secret == .apiKey("new-example-key"))
        #expect(replaced.approved == nil)
        #expect(replaced.customHeaders == headers)
    }

    @Test func scanHandoffRequiresConfirmationAfterCorrections() throws {
        let format = try #require(KeyFormat(.sonarr))
        let ocr = "O" + scanKey.dropFirst()
        let candidate = try #require(format.keys(in: [ocr]).first)
        #expect(candidate == scanKey)
        #expect(throws: SonarrKeyEntryError.scanNotConfirmed) {
            try SonarrKeyEntry.scanned(candidate, confirmed: false)
        }
        #expect(throws: SonarrKeyEntryError.invalidScannedKey) {
            try SonarrKeyEntry.scanned(ocr, confirmed: true)
        }

        let corrected = "A" + candidate.dropFirst()
        let credentials = try SonarrKeyEntry.scanned(corrected, confirmed: true)
        #expect(credentials.secret == .apiKey(corrected))
        #expect(credentials.approved == nil)

        let allLetters = String(repeating: "Ab", count: 16)
        #expect(try SonarrKeyEntry.scanned(allLetters, confirmed: true).secret == .apiKey(allLetters))
    }

    @Test func rejectsInexactScanCandidates() {
        for candidate in ["", String(scanKey.dropLast()), scanKey + "a", " " + scanKey, scanKey + "\n",
                          "０" + scanKey.dropFirst(), " " + scanKey.dropFirst(), "g" + scanKey.dropFirst()] {
            #expect(throws: SonarrKeyEntryError.invalidScannedKey) {
                try SonarrKeyEntry.scanned(candidate, confirmed: true)
            }
        }
    }

    @Test func bothEntryPathsApplyProxyHeaderPolicyToCurrentAndPreviousKeys() throws {
        let saved = ServiceCredentials(secret: .apiKey(savedKey))
        let oldBasic = Data(":\(savedKey)".utf8).base64EncodedString()
        for headers in [["x-api-key": "reserved"], ["X-Proxy": "a\r\nb"], ["X-Proxy": "a", "x-proxy": "b"],
                        ["X-Proxy": scanKey], ["Authorization": "Bearer \(scanKey)"],
                        ["X-Proxy": savedKey], ["Authorization": "Basic \(oldBasic)"]] {
            #expect(throws: SonarrKeyEntryError.invalidProxyHeaders) {
                try SonarrKeyEntry.manual(scanKey, editing: saved, customHeaders: headers)
            }
            #expect(throws: SonarrKeyEntryError.invalidProxyHeaders) {
                try SonarrKeyEntry.scanned(scanKey, confirmed: true, editing: saved, customHeaders: headers)
            }
        }
        let headers = ["X-Proxy": "independent-example-value"]
        let credentials = try SonarrKeyEntry.scanned(scanKey, confirmed: true, editing: saved, customHeaders: headers)
        #expect(credentials.customHeaders == headers)
    }

    @Test func descriptionsAndReflectionHideEntryValues() throws {
        let proxy = "example-proxy-secret"
        let credentials = try SonarrKeyEntry.manual(scanKey, customHeaders: ["X-Proxy": proxy])
        var successDump = ""
        dump(credentials, to: &successDump)
        let failed = Result { try SonarrKeyEntry.manual(scanKey, customHeaders: ["X-Api-Key": proxy]) }
        var failureDump = ""
        dump(failed, to: &failureDump)
        for text in [String(describing: credentials), String(reflecting: credentials), successDump,
                     String(describing: failed), String(reflecting: failed), failureDump] {
            #expect(!text.contains(scanKey))
            #expect(!text.contains(proxy))
        }
    }
}
