import Foundation
import MothershipCore
import Testing

struct SonarrAddressPreviewTests {
    @Test(arguments: [
        ("192.168.1.10:8989", "http://192.168.1.10:8989", AddressSafety.homeNetwork),
        ("nas.home.arpa:8989/series/example-show?tab=history#top", "http://nas.home.arpa:8989", .homeNetwork),
        ("100.64.0.10:8989", "http://100.64.0.10:8989", .tailscale),
        ("nas.tail1234.ts.net:8989/settings/general", "http://nas.tail1234.ts.net:8989", .tailscale),
        ("[fd7a:115c:a1e0::1]:8989", "http://[fd7a:115c:a1e0::1]:8989", .tailscale),
        ("sonarr.example.com/sonarr", "https://sonarr.example.com/sonarr", .encrypted),
        ("  https://sonarr.example.com/sonarr/series/show  ", "https://sonarr.example.com/sonarr", .encrypted),
        ("http://sonarr.example.com:8989/sonarr", "http://sonarr.example.com:8989/sonarr", .publicPlain),
        ("http://203.0.113.10:8989", "http://203.0.113.10:8989", .publicPlain)
    ])
    func normalizesAndClassifiesSonarrPreview(
        input: String,
        expectedURL: String,
        expectedSafety: AddressSafety
    ) throws {
        let parsed = try AddressParser.parse(input)
        #expect(parsed.absoluteString == expectedURL)
        #expect(AddressSafety.classify(parsed) == expectedSafety)
    }

    @Test(arguments: [
        ("", AddressProblem.empty),
        ("   ", .empty),
        ("http://user:pass@192.168.1.10:8989", .containsPassword),
        ("https://user@sonarr.example.com/sonarr", .containsPassword),
        ("ftp://192.168.1.10:8989", .unsupportedScheme),
        ("192.168.1.10:99999", .invalid),
        ("sonarr.example.com/sonarr\\admin", .invalid),
        ("http://sonarr.example.com/bad%2", .invalid)
    ])
    func rejectsUnsafeOrInvalidSonarrPreview(input: String, expectedProblem: AddressProblem) {
        #expect(throws: expectedProblem) {
            try AddressParser.parse(input)
        }
    }
}
