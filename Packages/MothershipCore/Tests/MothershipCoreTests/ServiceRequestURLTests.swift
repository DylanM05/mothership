import Foundation
import Testing
@testable import MothershipCore

@Suite struct ServiceRequestURLTests {
    @Test func buildsRequestWithEncodedPrefixAndQuery() throws {
        let address = ServiceAddress(url: try #require(URL(string: "https://sample@nas.example/proxy%2Fname/?old=1#fragment")))
        var request = ServiceRequest(method: "POST", path: "/api/a b%2Fc",
                                     query: [URLQueryItem(name: "a+b", value: "b c+d")], body: Data("body".utf8), timeout: 60)
        request.contentType = "text/plain"
        let result = try #require(request.urlRequest(for: address))
        #expect(result.url?.absoluteString == "https://nas.example/proxy%2Fname/api/a%20b%252Fc?a%2Bb=b%20c%2Bd")
        #expect(result.httpMethod == "POST" && result.timeoutInterval == 60 && result.httpBody == Data("body".utf8))
        #expect(result.value(forHTTPHeaderField: "Accept") == "application/json")
        #expect(result.value(forHTTPHeaderField: "Content-Type") == "text/plain")
    }

    @Test func rejectsInvalidPathsAndAddresses() {
        let address = ServiceAddress(url: URL(string: "https://nas.example/proxy")!)
        for path in ["api", "/../api", "/a/./b", "/a/../../b", "/..\\api"] {
            #expect(ServiceRequest(path: path).urlRequest(for: address) == nil)
        }
        #expect(ServiceRequest(path: "/").urlRequest(for: ServiceAddress(url: URL(string: "file:///tmp")!)) == nil)
    }

    @Test func omitsContentTypeWithoutBody() throws {
        let result = try #require(ServiceRequest(path: "/api").urlRequest(for: ServiceAddress(url: URL(string: "http://nas:8989")!)))
        #expect(result.url?.absoluteString == "http://nas:8989/api")
        #expect(result.value(forHTTPHeaderField: "Content-Type") == nil)
    }
}
