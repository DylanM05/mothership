import Foundation
import Testing
import MothershipCore

private struct StatusTransport: ServiceTransport {
    let sendRequest: @Sendable (ServiceRequest) async throws -> ServiceResponse
    func send(_ request: ServiceRequest) async throws -> ServiceResponse { try await sendRequest(request) }
}

private actor CallCounter {
    private(set) var count = 0
    func increment() { count += 1 }
}

private func statusResponse(_ app: String, _ version: String, status: Int = 200) throws -> ServiceResponse {
    let data = try JSONSerialization.data(withJSONObject: ["appName": app, "version": version])
    return ServiceResponse(status: status, data: data)
}

@Suite struct SonarrStatusClientTests {
    @Test func authenticatedRequestAndSupportedVersions() async throws {
        for version in ["4.0.9.2244", "10.0.0", "4.0", "4", "4.0.0-develop"] {
            let transport = StatusTransport { request in
                #expect(request.method == "GET")
                #expect(request.path == "/api/v3/system/status")
                #expect(request.query.isEmpty && request.body == nil && request.sendsKey)
                return try statusResponse("SoNaRr", version)
            }
            let result = try await SonarrStatusClient(transport: transport).status()
            #expect(result.version == version)
        }
    }

    @Test func rejectsWrongServiceAndUnsupportedVersions() async throws {
        for (app, version, expected) in [("Radarr", "5.1", SonarrStatusError.wrongService),
                                         ("Sonarr", "3.0.10.1567", .unsupportedVersion),
                                         ("Sonarr", "invalid-secret", .unsupportedVersion),
                                         ("Sonarr", "", .unsupportedVersion),
                                         ("Sonarr", ".4.0", .unsupportedVersion),
                                         ("Sonarr", "+4", .unsupportedVersion),
                                         ("Sonarr", "+4.0", .unsupportedVersion),
                                         ("Sonarr", "-4.0", .unsupportedVersion),
                                         ("Sonarr", " 4.0", .unsupportedVersion),
                                         ("Sonarr", "4 .0", .unsupportedVersion),
                                         ("Sonarr", "٤.0", .unsupportedVersion),
                                         ("Sonarr", "999999999999999999999999999999.0", .unsupportedVersion),
                                         ("Sonarr", "9223372036854775808.0", .unsupportedVersion)] {
            let client = SonarrStatusClient(transport: StatusTransport { _ in try statusResponse(app, version) })
            await #expect(throws: expected) { try await client.status() }
        }
    }

    @Test func rejectsNonSuccessAndMalformedResponses() async throws {
        let unauthorized = SonarrStatusClient(transport: StatusTransport { _ in try statusResponse("Sonarr", "4.0", status: 401) })
        await #expect(throws: SonarrStatusError.httpStatus(401)) { try await unauthorized.status() }
        let malformed = SonarrStatusClient(transport: StatusTransport { _ in ServiceResponse(status: 200, data: Data("<html>secret</html>".utf8)) })
        await #expect(throws: SonarrStatusError.badResponse) { try await malformed.status() }
    }

    @Test func mapsFailuresAndCancellation() async {
        struct PrivateError: Error {}
        let failed = SonarrStatusClient(transport: StatusTransport { _ in throw PrivateError() })
        await #expect(throws: ServiceError.unreachable) { try await failed.status() }
        let cancelled = SonarrStatusClient(transport: StatusTransport { _ in throw CancellationError() })
        await #expect(throws: ServiceError.cancelled) { try await cancelled.status() }
    }

    @Test func cancellationBeforeTransportSkipsSend() async {
        let calls = CallCounter()
        let client = SonarrStatusClient(transport: StatusTransport { _ in
            await calls.increment()
            return try statusResponse("Sonarr", "4.0.9.2244")
        })
        let task = Task {
            withUnsafeCurrentTask { $0?.cancel() }
            return try await client.status()
        }
        await #expect(throws: ServiceError.cancelled) { try await task.value }
        #expect(await calls.count == 0)
    }

    @Test func cancellationAfterTransportDiscardsResponse() async {
        let client = SonarrStatusClient(transport: StatusTransport { _ in
            withUnsafeCurrentTask { $0?.cancel() }
            return try statusResponse("Sonarr", "4.0.9.2244")
        })
        let task = Task { try await client.status() }
        await #expect(throws: ServiceError.cancelled) { try await task.value }
    }

    @Test func cancellationOverridesNonCancellationTransportError() async {
        struct PrivateError: Error {}
        let client = SonarrStatusClient(transport: StatusTransport { _ in
            withUnsafeCurrentTask { $0?.cancel() }
            throw PrivateError()
        })
        let task = Task { try await client.status() }
        await #expect(throws: ServiceError.cancelled) { try await task.value }
    }
}
