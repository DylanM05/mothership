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

    @Test func redirectValidation() throws {
        let source = try #require(URL(string: "https://nas/a"))
        var request = URLRequest(url: try #require(URL(string: "https://NAS:443/b")))
        request.setValue("example", forHTTPHeaderField: "X-Example")
        let original = ServiceRequest(path: "/a")
        var checks = 0
        let result = try TrustPolicy.validateRedirect(request, from: source, original: original) { checks += 1 }
        #expect(result == request)
        #expect(result.value(forHTTPHeaderField: "X-Example") == "example")
        #expect(checks == 1)

        let other = URLRequest(url: try #require(URL(string: "https://another.example.invalid/")))
        #expect(throws: ServiceError.redirectBlocked) {
            try TrustPolicy.validateRedirect(other, from: source, original: original) { checks += 1 }
        }
        #expect(throws: ServiceError.redirectBlocked) {
            try TrustPolicy.validateRedirect(request, from: nil, original: original) { checks += 1 }
        }
        request.url = nil
        #expect(throws: ServiceError.redirectBlocked) {
            try TrustPolicy.validateRedirect(request, from: source, original: original) { checks += 1 }
        }
        #expect(checks == 1)
    }

    @Test func redirectReplayRequiresSafeOriginalAndSameMethod() throws {
        let url = try #require(URL(string: "https://nas/a"))
        let cases: [(ServiceRequest, String, Bool)] = [
            (.init(path: "/a"), "GET", true),
            (.init(method: "POST", path: "/a", isReadOnlyRPC: true), "POST", true),
            (.init(path: "/a", isAction: true), "GET", false),
            (.init(method: "POST", path: "/a", isAction: true), "POST", false),
            (.init(method: "POST", path: "/a"), "POST", false),
            (.init(method: "POST", path: "/a"), "GET", false),
            (.init(method: "POST", path: "/a", isReadOnlyRPC: true, isAction: true), "GET", false),
            (.init(method: "POST", path: "/a", isReadOnlyRPC: true), "GET", false),
            (.init(path: "/a"), "POST", false)
        ]
        for (original, method, allowed) in cases {
            var request = URLRequest(url: url)
            request.httpMethod = method
            var checks = 0
            if allowed {
                #expect(try TrustPolicy.validateRedirect(request, from: url, original: original) { checks += 1 } == request)
                #expect(checks == 1)
            } else {
                #expect(throws: ServiceError.redirectBlocked) {
                    try TrustPolicy.validateRedirect(request, from: url, original: original) { checks += 1 }
                }
                #expect(checks == 0)
            }
        }
    }

    @Test func redirectRecheckErrors() throws {
        let url = try #require(URL(string: "https://nas/a"))
        let request = URLRequest(url: url)
        let original = ServiceRequest(path: "/a")
        #expect(throws: ServiceError.tailscaleOff) {
            try TrustPolicy.validateRedirect(request, from: url, original: original) { throw ServiceError.tailscaleOff }
        }
        #expect(throws: ServiceError.cancelled) {
            try TrustPolicy.validateRedirect(request, from: url, original: original) { throw CancellationError() }
        }
        #expect(throws: ServiceError.cancelled) {
            try TrustPolicy.validateRedirect(request, from: url, original: original) { throw URLError(.timedOut) }
        }
    }
}
