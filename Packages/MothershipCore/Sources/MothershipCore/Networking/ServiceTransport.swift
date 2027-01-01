import Foundation

public struct ServiceRequest: Sendable, Hashable {
    public var method: String
    /// Path below the service's address, starting with a slash.
    public var path: String
    public var query: [URLQueryItem]
    public var body: Data?
    var isReadOnlyRPC = false
    // Some service APIs use GET for actions, such as terminating playback.
    var isAction = false
    var canReplay: Bool { !isAction && (method == "GET" || isReadOnlyRPC) }
    public var contentType = "application/json"
    public var timeout: TimeInterval
    /// False for probes that check a server's identity before sending credentials.
    public var sendsKey: Bool

    public init(method: String = "GET", path: String, query: [URLQueryItem] = [], body: Data? = nil,
                timeout: TimeInterval = 15, sendsKey: Bool = true) {
        self.method = method
        self.path = path
        self.query = query
        self.body = body
        self.timeout = timeout
        self.sendsKey = sendsKey
    }
}

/// A transport for exchanging requests and responses with a service.
/// Responses outside the 200–299 range are thrown as errors.
public protocol ServiceTransport: Sendable {
    func send(_ request: ServiceRequest) async throws -> ServiceResponse
}

extension ServiceRequest: CustomStringConvertible, CustomDebugStringConvertible, CustomReflectable {
    public var description: String { "ServiceRequest(details hidden)" }
    public var debugDescription: String { description }
    public var customMirror: Mirror { Mirror(self, children: []) }
}
