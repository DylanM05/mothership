import Foundation

/// A credential-free check for Sonarr's `/ping` endpoint.
/// Matching this response does not authorize sending credentials.
public enum SonarrPing {
    public enum Failure: Error, Equatable, Sendable {
        /// The server responded, but not with HTTP 200 and JSON `{"status":"OK"}`.
        case unexpectedResponse
        /// The transport failed to reach the service, was cancelled, or threw an error.
        case transport(ServiceError)
    }

    /// Credential-free `GET /ping` request with a 10-second request timeout and no query or body.
    public static let request = ServiceRequest(
        method: "GET",
        path: "/ping",
        query: [],
        body: nil,
        timeout: 10,
        sendsKey: false
    )

    /// Returns true only for HTTP 200 with a JSON object whose `status` field is `"OK"`.
    public static func matches(_ response: ServiceResponse) -> Bool {
        struct Payload: Decodable {
            let status: String
        }
        guard response.status == 200,
              let payload = try? JSONDecoder().decode(Payload.self, from: response.data) else {
            return false
        }
        return payload.status == "OK"
    }

    /// Checks `/ping` on the given service base address using the credential-free HTTP transport.
    /// The probe policy permits public HTTP addresses where platform restrictions allow them.
    /// Plain HTTP exposes the request path, including the base path.
    /// The transport uses a 30-second resource timeout.
    /// A successful result grants no credential or certificate approval.
    public static func check(address: ServiceAddress) async throws(Failure) {
        try await check(using: HTTPProbeTransport(address: address))
    }

    /// Sends `request` through `transport` and verifies the response with `matches(_:)`.
    /// Callers must still enforce address and trust policy before sending credentials.
    public static func check(using transport: any ServiceTransport) async throws(Failure) {
        if Task.isCancelled { throw .transport(.cancelled) }
        let response: ServiceResponse
        do {
            response = try await transport.send(request)
        } catch {
            if Task.isCancelled { throw .transport(.cancelled) }
            switch error as? HTTPProbeError {
            case .status, .unexpectedResponse, .bodyTooLarge:
                throw .unexpectedResponse
            case .invalidRequest, nil:
                throw .transport(ServiceError.transportFailure(error))
            }
        }
        if Task.isCancelled { throw .transport(.cancelled) }
        guard matches(response) else {
            throw .unexpectedResponse
        }
    }
}
