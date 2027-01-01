import Foundation
import MothershipCore
import Testing

struct AddressParserTests {
    @Test(arguments: [
        ("192.168.1.10:8989", "http://192.168.1.10:8989"),
        ("https://nas/path#\u{FE0F}fragment", "https://nas/path"),
        ("https://nas/path#50%", "https://nas/path"),
        ("https://nas/path?percent=100%", "https://nas/path"),
        ("[::1]:65535", "http://[::1]:65535"),
        ("nas:8989/", "http://nas:8989"),
        ("nas.local:8989", "http://nas.local:8989"),
        ("nas.tail1234.ts.net:8989", "http://nas.tail1234.ts.net:8989"),
        ("sonarr.example.com", "https://sonarr.example.com"),
        ("example.org:443/path?next=https://remote.example.org", "https://example.org:443/path"),
        ("  https://example.com/sonarr/  ", "https://example.com/sonarr"),
        ("http://nas:8989/settings/general", "http://nas:8989"),
        ("https://example.com/sonarr/series/some-show", "https://example.com/sonarr"),
        ("HTTPS://Example.com/?a=b#c", "https://example.com"),
        ("[fd7a::1]:8989", "http://[fd7a::1]:8989"),
        ("https://example.com/a%2Fb/series/show", "https://example.com/a%2Fb"),
        ("https://example.com/sonarr/%73eries/show", "https://example.com/sonarr")
    ])
    func cleansAddress(input: String, expected: String) throws {
        #expect(try AddressParser.parse(input).absoluteString == expected)
    }

    @Test(arguments: [
        ("", AddressProblem.empty), ("   ", .empty), ("ftp://nas", .unsupportedScheme),
        ("http://", .invalid), ("my server", .invalid), ("nas:99999", .invalid),
        ("nas:", .invalid), ("nas:0", .invalid), ("[::1]:65536", .invalid),
        ("http://[abc]", .invalid), ("http://me:pw@nas:99999", .containsPassword),
        ("https://nas:99999999999999999999999999", .invalid),
        ("http://nas/bad%2", .invalid), ("http://nas\\evil", .invalid),
        ("http://me:pw@nas:8989", .containsPassword), ("http://me@nas", .containsPassword)
    ])
    func refusesBadAddress(input: String, problem: AddressProblem) {
        #expect(throws: problem) { try AddressParser.parse(input) }
    }

    @Test func bookmarkPreservesAddress() throws {
        let url = try AddressParser.bookmark("  https://example.com/sonarr/series/show  ")
        #expect(url.absoluteString == "https://example.com/sonarr/series/show")
    }

    @Test func bookmarkRejectsCredentials() {
        #expect(throws: AddressProblem.containsPassword) {
            try AddressParser.bookmark("https://user:password@nas/page")
        }
    }

    @Test(arguments: [
        "https://nas%2Fother/page", "https://nas:65536/page", "https://[nas]/page",
        "nas", "https://nas/path?query=1", "https://nas/path#fragment",
        "https://nas/a%40b", "https://nas/a%3Fb", "https://nas/a\\b", "https://nas/bad%2"
    ])
    func refusesBadBookmark(input: String) {
        #expect(throws: AddressProblem.invalid) { try AddressParser.bookmark(input) }
    }
}
