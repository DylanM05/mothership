import Foundation
import Testing
@testable import MothershipCore

private struct ScriptedTransport: ServiceTransport {
    let script: @Sendable (ServiceRequest) throws -> ServiceResponse

    func send(_ request: ServiceRequest) async throws -> ServiceResponse {
        try script(request)
    }
}

@Suite struct ServiceTransportTests {
    @Test(arguments: [
        ("GET", false, false, true),
        ("POST", false, false, false),
        ("POST", true, false, true),
        ("GET", false, true, false),
        ("GET", true, true, false),
        ("POST", true, true, false),
        ("get", false, false, false)
    ])
    func replayRules(method: String, readOnly: Bool, action: Bool, expected: Bool) {
        var request = ServiceRequest(method: method, path: "/")
        request.isReadOnlyRPC = readOnly
        request.isAction = action
        #expect(request.canReplay == expected)
    }

    private func expectHidden<T>(_ value: T, description: String) {
        #expect(String(describing: value) == description)
        #expect(String(reflecting: value) == description)
        #expect(Mirror(reflecting: value).children.isEmpty)
        var output = ""
        dump(value, to: &output)
        #expect(output.contains(description))
        #expect(!output.lowercased().contains("private"))
    }

    @Test func requestAndResponseHideDetails() {
        var request = ServiceRequest(method: "PRIVATE_METHOD", path: "/private-path",
                                     query: [URLQueryItem(name: "private-query", value: "private-value")],
                                     body: Data("private-body".utf8))
        request.contentType = "private-content-type"
        let response = ServiceResponse(status: 299, headers: ["private-header": "private-value"],
                                       data: Data("private-data".utf8))
        expectHidden(request, description: "ServiceRequest(details hidden)")
        expectHidden(response, description: "ServiceResponse(details hidden)")
    }

    @Test func scriptedTransportPassesRequestAndResponse() async throws {
        let request = ServiceRequest(method: "POST", path: "/example", query: [URLQueryItem(name: "page", value: "1")],
                                     body: Data("body".utf8), timeout: 5, sendsKey: false)
        let transport: any ServiceTransport = ScriptedTransport { received in
            #expect(received == request)
            return ServiceResponse(status: 201, headers: ["Content-Type": "text/plain"], data: Data("ok".utf8))
        }
        let response = try await transport.send(request)
        #expect(response.status == 201)
        #expect(response.headers["Content-Type"] == "text/plain")
        #expect(response.data == Data("ok".utf8))
    }

    @Test func requestDefaults() {
        let defaults = ServiceRequest(path: "/")
        #expect(defaults.method == "GET")
        #expect(defaults.query.isEmpty && defaults.body == nil)
        #expect(defaults.contentType == "application/json")
        #expect(defaults.timeout == 15 && defaults.sendsKey)
    }
}
