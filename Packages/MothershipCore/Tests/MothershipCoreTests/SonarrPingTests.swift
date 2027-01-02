import Foundation
import Testing
@testable import MothershipCore

private final class RecordingTransport: ServiceTransport, @unchecked Sendable {
    private let lock = NSLock()
    private var _requests: [ServiceRequest] = []
    private let handler: @Sendable (ServiceRequest) async throws -> ServiceResponse

    var requests: [ServiceRequest] {
        lock.withLock { _requests }
    }

    init(_ handler: @escaping @Sendable (ServiceRequest) async throws -> ServiceResponse) {
        self.handler = handler
    }

    func send(_ request: ServiceRequest) async throws -> ServiceResponse {
        lock.withLock { _requests.append(request) }
        return try await handler(request)
    }
}

@Suite struct SonarrPingTests {
    @Test func requestDefinition() {
        let request = SonarrPing.request
        #expect(request.method == "GET")
        #expect(request.path == "/ping")
        #expect(request.query.isEmpty)
        #expect(request.body == nil)
        #expect(request.timeout == 10)
        #expect(!request.sendsKey)
        #expect(!request.isAction)
        #expect(request.canReplay)
    }

    @Test func matchesExactHTTP200StatusOK() {
        #expect(SonarrPing.matches(ServiceResponse(status: 200, data: Data(#"{"status":"OK"}"#.utf8))))
        #expect(SonarrPing.matches(ServiceResponse(status: 200, data: Data(#"{"status":"OK","extra":true}"#.utf8))))
    }

    @Test(arguments: [
        (200, #"{"status":"ok"}"#),
        (200, #"{"status":"OK "}"#),
        (200, #"{"status":""}"#),
        (200, #"{"status":true}"#),
        (200, #"{}"#),
        (200, #"<html>router login</html>"#),
        (200, ""),
        (201, #"{"status":"OK"}"#),
        (401, #"{"status":"OK"}"#),
        (404, #"{"status":"OK"}"#),
        (500, #"{"status":"OK"}"#)
    ])
    func rejectsNonMatchingResponses(status: Int, body: String) {
        let response = ServiceResponse(status: status, data: Data(body.utf8))
        #expect(!SonarrPing.matches(response))
    }

    @Test func checkSucceedsAndSendsPingRequest() async throws {
        let transport = RecordingTransport { _ in
            ServiceResponse(status: 200, data: Data(#"{"status":"OK"}"#.utf8))
        }
        try await SonarrPing.check(using: transport)
        #expect(transport.requests == [SonarrPing.request])
    }

    @Test func checkReportsMismatchSeparatelyFromTransportFailures() async {
        let mismatch = RecordingTransport { _ in
            ServiceResponse(status: 200, data: Data("<html>login</html>".utf8))
        }
        await #expect(throws: SonarrPing.Failure.unexpectedResponse) {
            try await SonarrPing.check(using: mismatch)
        }
        #expect(mismatch.requests == [SonarrPing.request])
    }

    @Test(arguments: [
        URLError.Code.notConnectedToInternet,
        .cannotConnectToHost,
        .cannotFindHost,
        .timedOut
    ])
    func checkReportsOfflineFailure(code: URLError.Code) async {
        let offline = RecordingTransport { _ in throw URLError(code) }
        await #expect(throws: SonarrPing.Failure.transport(.unreachable)) {
            try await SonarrPing.check(using: offline)
        }
    }

    @Test func checkReportsCancellation() async {
        let cancelledError = RecordingTransport { _ in throw CancellationError() }
        await #expect(throws: SonarrPing.Failure.transport(.cancelled)) {
            try await SonarrPing.check(using: cancelledError)
        }

        let urlCancelled = RecordingTransport { _ in throw URLError(.cancelled) }
        await #expect(throws: SonarrPing.Failure.transport(.cancelled)) {
            try await SonarrPing.check(using: urlCancelled)
        }
    }

    @Test func checkHonorsPreCancelledTaskWithoutSending() async {
        let transport = RecordingTransport { _ in
            ServiceResponse(status: 200, data: Data(#"{"status":"OK"}"#.utf8))
        }
        let task = Task { () async -> SonarrPing.Failure? in
            withUnsafeCurrentTask { $0?.cancel() }
            do {
                try await SonarrPing.check(using: transport)
                return nil
            } catch {
                return error as? SonarrPing.Failure
            }
        }
        let failure = await task.value
        #expect(failure == .transport(.cancelled))
        #expect(transport.requests.isEmpty)
    }

    @Test func checkPrefersCancellationWhenTransportReturnsAfterCancel() async {
        let transport = RecordingTransport { _ in
            withUnsafeCurrentTask { $0?.cancel() }
            return ServiceResponse(status: 200, data: Data(#"{"status":"OK"}"#.utf8))
        }
        let task = Task { () async -> SonarrPing.Failure? in
            do {
                try await SonarrPing.check(using: transport)
                return nil
            } catch {
                return error as? SonarrPing.Failure
            }
        }
        let failure = await task.value
        #expect(failure == .transport(.cancelled))
        #expect(transport.requests == [SonarrPing.request])
    }

    @Test func checkPrefersCancellationWhenTransportThrowsAfterCancel() async {
        let transport = RecordingTransport { _ in
            withUnsafeCurrentTask { $0?.cancel() }
            throw URLError(.cannotConnectToHost)
        }
        let task = Task { () async -> SonarrPing.Failure? in
            do {
                try await SonarrPing.check(using: transport)
                return nil
            } catch {
                return error as? SonarrPing.Failure
            }
        }
        let failure = await task.value
        #expect(failure == .transport(.cancelled))
        #expect(transport.requests == [SonarrPing.request])
    }

    @Test func checkDoesNotLeakSecretErrorText() async {
        let sentinel = "transport-detail-sentinel"
        let failing = RecordingTransport { _ in
            throw NSError(domain: "TestTransport", code: 1, userInfo: [NSLocalizedDescriptionKey: sentinel])
        }
        do {
            try await SonarrPing.check(using: failing)
            Issue.record("Expected transport failure")
        } catch {
            #expect(error == .transport(.unreachable))
            #expect(!String(describing: error).contains(sentinel))
            #expect(!String(reflecting: error).contains(sentinel))
        }
    }
}
