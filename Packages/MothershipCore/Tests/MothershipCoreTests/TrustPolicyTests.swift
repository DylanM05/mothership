import Foundation
import Testing
@testable import MothershipCore

struct TrustPolicyTests {
    @Test func certificates() {
        #expect(TrustPolicy.decide(systemTrusts: true, accepted: "aa", actual: "bb") == .accept)
        #expect(TrustPolicy.decide(systemTrusts: false, accepted: nil, actual: "bb") == .untrusted("bb"))
        #expect(TrustPolicy.decide(systemTrusts: false, accepted: "bb", actual: "bb") == .accept)
        #expect(TrustPolicy.decide(systemTrusts: false, accepted: "aa", actual: "bb") == .changed(old: "aa", new: "bb"))
        #expect(TrustPolicy.decide(systemTrusts: false, accepted: "", actual: "") == .untrusted(""))
        #expect(TrustPolicy.decide(systemTrusts: true, accepted: nil, actual: "") == .accept)
    }

    @Test(arguments: [
        ("http://nas:8989/a", "http://nas:8989/b", true),
        ("http://nas/a", "https://nas/a", false),
        ("https://nas/a", "http://nas/a", false),
        ("https://nas/a", "https://auth.example.com/", false),
        ("https://nas/a", "https://nas:444/a", false),
        ("https://nas/a", "https://NAS:443/b", true),
        ("http://nas/a", "http://NAS:80/b", true),
        ("https://%6Eas/a", "https://nas/b", false),
        ("https://%6Eas/a", "https://%6eas/b", true),
        ("https://user@nas/a", "https://nas/b", false),
        ("https://nas/a", "https://user@nas/b", false),
        ("ftp://nas/a", "ftp://nas/b", false),
        ("/a", "/b", false),
        ("https://nas:0/a", "https://nas:0/b", false),
        ("https://nas:65536/a", "https://nas:65536/b", false),
        ("https://nas:/a", "https://nas:/b", false)
    ])
    func redirects(from: String, to: String, allowed: Bool) throws {
        let source = try #require(URL(string: from))
        let destination = try #require(URL(string: to))
        #expect(TrustPolicy.allowsRedirect(from: source, to: destination) == allowed)
    }
}
