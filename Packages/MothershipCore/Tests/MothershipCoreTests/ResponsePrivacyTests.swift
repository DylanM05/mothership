import Foundation
import Testing
@testable import MothershipCore

struct ResponsePrivacyTests {
    private func request(_ path: String, body: Bool = false, stream: Bool = false) -> URLRequest {
        var request = URLRequest(url: URL(string: "https://example.com" + path)!)
        if body { request.httpBody = Data("sample".utf8) }
        if stream { request.httpBodyStream = InputStream(data: Data("sample".utf8)) }
        return request
    }

    @Test(arguments: ["config", "applications", "indexer", "indexerproxy", "downloadclient",
                      "notification", "importlist", "metadata", "search", "auth"])
    func sensitiveComponentsAreSuppressed(component: String) {
        #expect(request("/api/v3/\(component)").suppressesServerErrorDetail(hasSessionHeader: false))
    }

    @Test(arguments: ["/CONFIG", "/prefix/%61uth", "/prefix%2FSeArCh/items", "/api/v3%2Fmetadata"])
    func decodedComponentsAreCaseInsensitive(path: String) {
        #expect(request(path).suppressesServerErrorDetail(hasSessionHeader: false))
    }

    @Test func sessionAndMissingURLFailClosed() {
        #expect(request("/public").suppressesServerErrorDetail(hasSessionHeader: true))
        var missing = request("/public")
        missing.url = nil
        #expect(missing.suppressesServerErrorDetail(hasSessionHeader: false))
    }

    @Test(arguments: ["/api/v3/items", "/proxy/api/v12/items", "/api/v3"])
    func versionedAPIAllowsBodyDetail(path: String) {
        #expect(!request(path, body: true).suppressesServerErrorDetail(hasSessionHeader: false))
        #expect(!request(path, stream: true).suppressesServerErrorDetail(hasSessionHeader: false))
    }

    @Test(arguments: ["/public", "/api/v", "/api/v3extra", "/api/v٣/items", "/otherapi/v3", "/api/v3extra/items", "/proxy/API/V12/items",
                      "/proxy/api%2Fv3/items", "/api//v3/items", "/api/v3/../items"])
    func otherBodiesSuppressDetail(path: String) {
        #expect(request(path, body: true).suppressesServerErrorDetail(hasSessionHeader: false))
        #expect(request(path, stream: true).suppressesServerErrorDetail(hasSessionHeader: false))
    }

    @Test func publicBodylessRequestsAllowDetail() {
        #expect(!request("/public/configuration").suppressesServerErrorDetail(hasSessionHeader: false))
    }
}
