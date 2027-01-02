import Foundation
import Testing
@testable import MothershipCore

struct HTTPTaskGuardTests {
    @Test func certificatesAndFirstRefusal() {
        let guarder = HTTPTaskGuard(acceptedCertificate: "aa", original: .init(path: "/"), recheck: {})
        #expect(guarder.evaluateTrust(systemTrusts: true, fingerprint: "bb"))
        #expect(guarder.evaluateTrust(systemTrusts: false, fingerprint: "aa"))
        #expect(!guarder.evaluateTrust(systemTrusts: false, fingerprint: "bb"))
        #expect(guarder.problem == .certificateChanged(old: "aa", new: "bb"))
        #expect(!guarder.evaluateTrust(systemTrusts: false, fingerprint: ""))
        #expect(guarder.problem == .certificateChanged(old: "aa", new: "bb"))

        let missing = HTTPTaskGuard(acceptedCertificate: nil, original: .init(path: "/"), recheck: {})
        #expect(!missing.evaluateTrust(systemTrusts: true, fingerprint: nil))
        #expect(missing.problem == .certificateUntrusted(fingerprint: ""))

        let unknown = HTTPTaskGuard(acceptedCertificate: nil, original: .init(path: "/"), recheck: {})
        #expect(!unknown.evaluateTrust(systemTrusts: false, fingerprint: "cc"))
        #expect(unknown.problem == .certificateUntrusted(fingerprint: "cc"))
    }

    @Test func redirectsEnforceReplayAndRoute() throws {
        let source = try #require(URL(string: "https://nas/a"))
        let sameOrigin = URLRequest(url: try #require(URL(string: "https://nas/b")))
        let other = URLRequest(url: try #require(URL(string: "https://other/b")))
        let allowed = HTTPTaskGuard(acceptedCertificate: nil, original: .init(path: "/a"), recheck: {})
        #expect(allowed.redirect(sameOrigin, from: source) == sameOrigin)
        #expect(allowed.problem == nil)
        #expect(allowed.redirect(other, from: source) == nil)
        #expect(allowed.problem == .redirectBlocked)

        let write = HTTPTaskGuard(acceptedCertificate: nil, original: .init(method: "POST", path: "/a"), recheck: {})
        #expect(write.redirect(sameOrigin, from: source) == nil)
        #expect(write.problem == .redirectBlocked)
        let stale = HTTPTaskGuard(acceptedCertificate: nil, original: .init(path: "/a"), recheck: { throw ServiceError.tailscaleOff })
        #expect(stale.redirect(sameOrigin, from: source) == nil)
        #expect(stale.problem == .tailscaleOff)
        #expect(stale.redirect(other, from: source) == nil)
        #expect(stale.problem == .tailscaleOff)
        let unknown = HTTPTaskGuard(acceptedCertificate: nil, original: .init(path: "/a"), recheck: { throw CancellationError() })
        #expect(unknown.redirect(sameOrigin, from: source) == nil)
        #expect(unknown.problem == .cancelled)
    }

    @Test func delegateUsesResponseOrigin() async throws {
        let source = try #require(URL(string: "https://nas/a"))
        let destination = try #require(URL(string: "https://other/b"))
        let response = try #require(HTTPURLResponse(url: source, statusCode: 302, httpVersion: nil, headerFields: nil))
        let session = URLSession(configuration: .ephemeral)
        defer { session.invalidateAndCancel() }
        let task = session.dataTask(with: source)
        let guarder = HTTPTaskGuard(acceptedCertificate: nil, original: .init(path: "/a"), recheck: {})
        let result = await guarder.urlSession(session, task: task, willPerformHTTPRedirection: response, newRequest: URLRequest(url: destination))
        #expect(result == nil)
        #expect(guarder.problem == .redirectBlocked)
    }
}
