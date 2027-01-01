import Foundation
import Testing
@testable import MothershipCore

@Suite struct TransportFailureTests {
    @Test func permissionHintTakesPrecedenceOverCancellation() {
        let error = NSError(domain: NSURLErrorDomain, code: URLError.cancelled.rawValue,
                            userInfo: ["_NSURLErrorNWPathKey": "unsatisfied (LOCAL NETWORK PROHIBITED)"])
        #expect(ServiceError.transportFailure(error) == .localNetworkBlocked)
    }

    @Test func cancellationAndFallback() {
        #expect(ServiceError.transportFailure(CancellationError()) == .cancelled)
        #expect(ServiceError.transportFailure(URLError(.cancelled)) == .cancelled)
        let error = NSError(domain: "example", code: 1,
                            userInfo: [NSLocalizedDescriptionKey: "local network prohibited"])
        #expect(ServiceError.transportFailure(error) == .unreachable)
    }

    @Test(arguments: [URLError.Code.cannotConnectToHost, .cannotFindHost, .dnsLookupFailed,
                      .timedOut, .networkConnectionLost, .notConnectedToInternet])
    func connectionFailures(code: URLError.Code) {
        #expect(ServiceError.transportFailure(URLError(code)) == .unreachable)
    }

    @Test func preservesTypedErrors() {
        #expect(ServiceError.transportFailure(ServiceError.tailscaleOff) == .tailscaleOff)
    }
}
