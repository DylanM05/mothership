import Foundation

/// A credential-free transport used only to identify a service.
final class HTTPProbeTransport: ServiceTransport {
    typealias Exchange = @Sendable (URLRequest, HTTPTaskGuard) async throws -> (Data, URLResponse)

    static let bodyLimit = 1_048_576

    static func configuration() -> URLSessionConfiguration {
        let configuration = URLSessionConfiguration.service()
        configuration.timeoutIntervalForResource = 30
        return configuration
    }

    private let address: ServiceAddress
    private let tailscaleConnected: @Sendable () -> Bool
    private let exchange: Exchange
    private let session: URLSession?

    init(address: ServiceAddress, tailscaleConnected: @escaping @Sendable () -> Bool = TailscaleStatus.isConnected) {
        self.address = address
        self.tailscaleConnected = tailscaleConnected
        let session = URLSession(configuration: Self.configuration())
        self.session = session
        self.exchange = { request, guarder in
            let (bytes, response) = try await session.bytes(for: request, delegate: guarder)
            defer { bytes.task.cancel() }
            _ = try Self.accepted(response, guarder: guarder)
            var data = Data()
            for try await byte in bytes {
                guard data.count < Self.bodyLimit else { throw HTTPProbeError.bodyTooLarge }
                data.append(byte)
            }
            return (data, response)
        }
    }

    init(address: ServiceAddress, tailscaleConnected: @escaping @Sendable () -> Bool = TailscaleStatus.isConnected,
         exchange: @escaping Exchange) {
        self.address = address
        self.tailscaleConnected = tailscaleConnected
        self.exchange = exchange
        self.session = nil
    }

    deinit { session?.finishTasksAndInvalidate() }

    func send(_ request: ServiceRequest) async throws -> ServiceResponse {
        guard !request.sendsKey, request.method == "GET", request.canReplay, request.body == nil, request.query.isEmpty else {
            throw HTTPProbeError.invalidRequest
        }
        guard let parts = try? AddressParser.validatedComponents(address.url.absoluteString),
              parts.percentEncodedUser == nil, parts.percentEncodedPassword == nil,
              parts.percentEncodedQuery == nil, parts.percentEncodedFragment == nil,
              let prepared = request.urlRequest(for: address) else { throw HTTPProbeError.invalidRequest }
        let permit = RoutePermit.active
        let recheck: @Sendable () throws -> Void = { [address, tailscaleConnected] in
            guard !Task.isCancelled else { throw ServiceError.cancelled }
            try permit?.check()
            try SecretPolicy.check(address, sendsSecrets: false, tailscaleConnected: tailscaleConnected)
        }
        try recheck()
        let guarder = HTTPTaskGuard(acceptedCertificate: address.acceptedCertificate, original: request, recheck: recheck)
        let data: Data
        let response: URLResponse
        do {
            (data, response) = try await exchange(prepared, guarder)
        } catch let error as HTTPProbeError {
            try recheck()
            if let problem = guarder.problem { throw problem }
            throw error
        } catch {
            try recheck()
            throw guarder.problem ?? ServiceError.transportFailure(error)
        }
        try recheck()
        let http = try Self.accepted(response, guarder: guarder)
        guard data.count <= Self.bodyLimit else { throw HTTPProbeError.bodyTooLarge }
        return ServiceResponse(http: http, data: data)
    }
    private static func accepted(_ response: URLResponse, guarder: HTTPTaskGuard) throws -> HTTPURLResponse {
        if let problem = guarder.problem { throw problem }
        guard let http = response as? HTTPURLResponse else { throw HTTPProbeError.unexpectedResponse }
        guard http.isAccepted(probe: true, challenge: false) else { throw HTTPProbeError.status(http.statusCode) }
        return http
    }
}

enum HTTPProbeError: Error, Equatable, Sendable {
    case invalidRequest, unexpectedResponse, bodyTooLarge
    case status(Int)
}
