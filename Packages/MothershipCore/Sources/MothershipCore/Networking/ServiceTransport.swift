import Foundation

public struct ServiceRequest: Sendable, Hashable {
    public var method: String
    /// Path below the service's address, starting with a slash.
    public var path: String
    public var query: [URLQueryItem]
    public var body: Data?
    /// Marks an RPC as read-only, allowing it to be replayed unless it is an action.
    public internal(set) var isReadOnlyRPC: Bool
    /// Marks an action that must not be replayed, including actions using GET.
    public internal(set) var isAction: Bool
    /// Whether the request is safe to replay based on its method and flags.
    public var canReplay: Bool { !isAction && (method == "GET" || isReadOnlyRPC) }
    public var contentType = "application/json"
    public var timeout: TimeInterval
    /// False for probes that check a server's identity before sending credentials.
    public var sendsKey: Bool

    public init(method: String = "GET", path: String, query: [URLQueryItem] = [], body: Data? = nil,
                timeout: TimeInterval = 15, sendsKey: Bool = true,
                isReadOnlyRPC: Bool = false, isAction: Bool = false) {
        self.method = method
        self.path = path
        self.query = query
        self.body = body
        self.timeout = timeout
        self.sendsKey = sendsKey
        self.isReadOnlyRPC = isReadOnlyRPC
        self.isAction = isAction
    }
}

/// A transport for exchanging requests and responses with a service.
/// Implementations classify responses and may accept non-2xx statuses for protocol-specific exchanges.
public protocol ServiceTransport: Sendable {
    func send(_ request: ServiceRequest) async throws -> ServiceResponse
}

extension ServiceRequest: CustomStringConvertible, CustomDebugStringConvertible, CustomReflectable {
    public var description: String { "ServiceRequest(details hidden)" }
    public var debugDescription: String { description }
    public var customMirror: Mirror { Mirror(self, children: []) }
}
