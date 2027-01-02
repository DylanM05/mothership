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

    private let testAddress = ServiceAddress(url: URL(string: "https://example.invalid/sonarr%20base/")!)

    @Test func probeTransportSendsKeylessPingAndAcceptsStatusOK() async throws {
        let transport = HTTPProbeTransport(address: testAddress) { request, _ in
            #expect(request.url?.absoluteString == "https://example.invalid/sonarr%20base/ping")
            #expect(request.httpMethod == "GET")
            #expect(request.httpBody == nil)
            #expect(request.value(forHTTPHeaderField: "Accept") == "application/json")
            #expect(request.value(forHTTPHeaderField: "Authorization") == nil)
            #expect(request.value(forHTTPHeaderField: "X-Api-Key") == nil)
            let response = HTTPURLResponse(url: request.url!, statusCode: 200, httpVersion: nil, headerFields: nil)!
            return (Data(#"{"status":"OK"}"#.utf8), response)
        }
        try await SonarrPing.check(using: transport)
    }

    @Test(arguments: [
        "relative/path",
        "ftp://example.invalid",
        "http:///sonarr",
        "https://example.invalid:0",
        "https://example.invalid:65536",
        "https://user:password@example.invalid/sonarr",
        "https://%FF:%FF@example.invalid/",
        "https://%FF@example.invalid/",
        "https://example.invalid/sonarr?query=value",
        "https://example.invalid/sonarr#section",
        "https://example.invalid/sonarr?%FF",
        "https://example.invalid/sonarr#%FF"
    ])
    func invalidBaseAddressesFailBeforeExchange(address: String) async throws {
        let url = try #require(URL(string: address))
        let transport = HTTPProbeTransport(address: ServiceAddress(url: url)) { _, _ in
            Issue.record("Unexpected exchange")
            throw CancellationError()
        }
        await #expect(throws: SonarrPing.Failure.transport(.unreachable)) {
            try await SonarrPing.check(using: transport)
        }
    }

    @Test func addressCheckHonorsCancellation() async {
        let task = Task {
            withUnsafeCurrentTask { $0?.cancel() }
            try await SonarrPing.check(address: testAddress)
        }
        await #expect(throws: SonarrPing.Failure.transport(.cancelled)) {
            try await task.value
        }
    }

    @Test(arguments: [401, 403, 404, 500])
    func probeTransportMapsErrorStatusesToUnexpectedResponse(status: Int) async {
        let transport = HTTPProbeTransport(address: testAddress) { request, _ in
            let response = HTTPURLResponse(url: request.url!, statusCode: status, httpVersion: nil, headerFields: nil)!
            return (Data(#"{"status":"OK"}"#.utf8), response)
        }
        await #expect(throws: SonarrPing.Failure.unexpectedResponse) {
            try await SonarrPing.check(using: transport)
        }
    }

    @Test func probeTransportMapsUnexpectedResponseAndOversizedBody() async {
        let nonHTTP = HTTPProbeTransport(address: testAddress) { request, _ in
            (Data(), URLResponse(url: request.url!, mimeType: nil, expectedContentLength: 0, textEncodingName: nil))
        }
        await #expect(throws: SonarrPing.Failure.unexpectedResponse) {
            try await SonarrPing.check(using: nonHTTP)
        }

        let oversized = HTTPProbeTransport(address: testAddress) { request, _ in
            let response = HTTPURLResponse(url: request.url!, statusCode: 200, httpVersion: nil, headerFields: nil)!
            return (Data(count: HTTPProbeTransport.bodyLimit + 1), response)
        }
        await #expect(throws: SonarrPing.Failure.unexpectedResponse) {
            try await SonarrPing.check(using: oversized)
        }
    }

    @Test func probeTransportPreservesOfflineAndCertificateErrors() async {
        let cases: [(any Error & Sendable, ServiceError)] = [
            (URLError(.cannotConnectToHost), .unreachable),
            (ServiceError.certificateUntrusted(fingerprint: "sha256:test"), .certificateUntrusted(fingerprint: "sha256:test")),
            (ServiceError.certificateChanged(old: "sha256:old", new: "sha256:new"), .certificateChanged(old: "sha256:old", new: "sha256:new"))
        ]
        for (error, expected) in cases {
            let transport = HTTPProbeTransport(address: testAddress) { _, _ in throw error }
            await #expect(throws: SonarrPing.Failure.transport(expected)) {
                try await SonarrPing.check(using: transport)
            }
        }
    }

    @Test func checkPrefersCancellationOverProbeStatusError() async {
        let transport = RecordingTransport { _ in
            withUnsafeCurrentTask { $0?.cancel() }
            throw HTTPProbeError.status(500)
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
    }
}
