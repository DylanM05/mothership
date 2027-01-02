import Foundation
import Testing
@testable import MothershipCore

@Suite struct HTTPProbeTransportTests {
    private let address = ServiceAddress(url: URL(string: "https://example.invalid/base")!)
    private let probe = ServiceRequest(path: "/identity", sendsKey: false)

    @Test func sendsBuiltRequestAndConvertsAcceptedResponses() async throws {
        for status in [200, 299, 401, 409] {
            let transport = HTTPProbeTransport(address: address) { request, _ in
                #expect(request.url?.absoluteString == "https://example.invalid/base/identity")
                #expect(request.httpMethod == "GET")
                #expect(request.httpBody == nil)
                #expect(request.value(forHTTPHeaderField: "Authorization") == nil)
                let headers = status == 409 ? ["X-Transmission-Session-Id": "id"] : ["X-Test": "value"]
                return (Data([0, 255]), HTTPURLResponse(url: request.url!, statusCode: status, httpVersion: nil, headerFields: headers)!)
            }
            let response = try await transport.send(probe)
            #expect(response.status == status)
            #expect(response.data == Data([0, 255]))
            #expect(response.headers[status == 409 ? "x-transmission-session-id" : "x-test"] == (status == 409 ? "id" : "value"))
        }
    }

    @Test func rejectsNonProbeRequestsBeforeExchange() async {
        let transport = HTTPProbeTransport(address: address) { _, _ in Issue.record("Unexpected exchange"); throw CancellationError() }
        let requests = [ServiceRequest(path: "/"), ServiceRequest(method: "POST", path: "/", sendsKey: false),
                        ServiceRequest(path: "/", body: Data(), sendsKey: false),
                        ServiceRequest(path: "/", sendsKey: false, isAction: true),
                        ServiceRequest(path: "/", query: [.init(name: "token", value: "private")], sendsKey: false)]
        for request in requests {
            await #expect(throws: HTTPProbeError.invalidRequest) { try await transport.send(request) }
        }
    }

    @Test func refusalPrecedesReturnedRedirectAndTransportFailure() async throws {
        for fails in [false, true] {
            let transport = HTTPProbeTransport(address: address) { request, guarder in
                let other = URLRequest(url: URL(string: "https://other.invalid/")!)
                #expect(guarder.redirect(other, from: request.url) == nil)
                if fails { throw URLError(.cancelled) }
                return (Data(), HTTPURLResponse(url: request.url!, statusCode: 302, httpVersion: nil, headerFields: nil)!)
            }
            await #expect(throws: ServiceError.redirectBlocked) { try await transport.send(probe) }
        }
    }

    @Test func checksPermitAndTunnelAgainAfterExchange() async throws {
        let epoch = RouteEpoch()
        let permit = RoutePermit(epoch: epoch, generation: try #require(epoch.current))
        let transport = HTTPProbeTransport(address: address) { request, _ in
            epoch.invalidate()
            return (Data(), HTTPURLResponse(url: request.url!, statusCode: 200, httpVersion: nil, headerFields: nil)!)
        }
        await #expect(throws: ServiceError.cancelled) {
            try await RoutePermit.$active.withValue(permit) { try await transport.send(probe) }
        }
        let tunnel = HTTPProbeTransport(address: ServiceAddress(url: URL(string: "http://100.64.0.1")!), tailscaleConnected: { false }) { _, _ in
            Issue.record("Unexpected exchange")
            throw CancellationError()
        }
        await #expect(throws: ServiceError.tailscaleOff) { try await tunnel.send(probe) }
    }

    @Test func rejectsUnexpectedStatusesWithoutExposingBody() async {
        for status in [300, 403, 409, 500] {
            let transport = HTTPProbeTransport(address: address) { request, _ in
                (Data("private server message".utf8), HTTPURLResponse(url: request.url!, statusCode: status, httpVersion: nil, headerFields: nil)!)
            }
            await #expect(throws: HTTPProbeError.status(status)) { try await transport.send(probe) }
        }
    }
    @Test func mapsOfflineTransportErrors() async {
        for (error, expected) in [(URLError(.cancelled), ServiceError.cancelled),
                                  (URLError(.timedOut), ServiceError.unreachable)] {
            let transport = HTTPProbeTransport(address: address) { _, _ in throw error }
            await #expect(throws: expected) { try await transport.send(probe) }
        }
    }

    @Test func cancellationWithoutPermitIsCheckedBeforeAndAfterExchange() async {
        let before = HTTPProbeTransport(address: address) { _, _ in
            Issue.record("Unexpected exchange")
            throw CancellationError()
        }
        let alreadyCancelled = Task {
            withUnsafeCurrentTask { $0?.cancel() }
            return try await before.send(probe)
        }
        await #expect(throws: ServiceError.cancelled) { try await alreadyCancelled.value }

        let after = HTTPProbeTransport(address: address) { request, _ in
            withUnsafeCurrentTask { $0?.cancel() }
            return (Data(), HTTPURLResponse(url: request.url!, statusCode: 200, httpVersion: nil, headerFields: nil)!)
        }
        let cancelledDuringExchange = Task { try await after.send(probe) }
        await #expect(throws: ServiceError.cancelled) { try await cancelledDuringExchange.value }
    }

    @Test func boundsBodyAndSetsResourceDeadline() async {
        #expect(HTTPProbeTransport.configuration().timeoutIntervalForResource == 30)
        let transport = HTTPProbeTransport(address: address) { request, _ in
            (Data(count: HTTPProbeTransport.bodyLimit + 1), HTTPURLResponse(url: request.url!, statusCode: 200, httpVersion: nil, headerFields: nil)!)
        }
        await #expect(throws: HTTPProbeError.bodyTooLarge) { try await transport.send(probe) }
    }

    @Test func rejectedStatusTakesPrecedenceOverOversizedBody() async {
        let transport = HTTPProbeTransport(address: address) { request, _ in
            (Data(count: HTTPProbeTransport.bodyLimit + 1), HTTPURLResponse(url: request.url!, statusCode: 403, httpVersion: nil, headerFields: nil)!)
        }
        await #expect(throws: HTTPProbeError.status(403)) { try await transport.send(probe) }
    }

    @Test func detectsTunnelLossDuringExchange() async {
        let state = TunnelState()
        let transport = HTTPProbeTransport(address: ServiceAddress(url: URL(string: "http://100.64.0.1")!),
                                           tailscaleConnected: { state.connected }) { request, _ in
            state.disconnect()
            return (Data(), HTTPURLResponse(url: request.url!, statusCode: 200, httpVersion: nil, headerFields: nil)!)
        }
        await #expect(throws: ServiceError.tailscaleOff) { try await transport.send(probe) }
    }

}


private final class TunnelState: @unchecked Sendable {
    private let lock = NSLock()
    private var value = true
    var connected: Bool { lock.withLock { value } }
    func disconnect() { lock.withLock { value = false } }
}
