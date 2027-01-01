import Foundation

public struct ServiceAddress: Codable, Hashable, Sendable {
    public var url: URL {
        didSet { if url != oldValue { acceptedCertificate = nil } }
    }
    /// SHA-256 of a certificate iOS doesn't trust but the user accepted, in lowercase hex.
    public var acceptedCertificate: String?

    public init(url: URL, acceptedCertificate: String? = nil) {
        self.url = url
        self.acceptedCertificate = acceptedCertificate
    }
}

public struct ServiceConnection: Identifiable, Codable, Hashable, Sendable {
    public let id: UUID
    public let kind: ServiceKind
    public var name: String
    public var local: ServiceAddress?
    public var second: ServiceAddress?
    public var isDemo: Bool
    /// Set when the addresses come from a machine. Nil when they were typed in full.
    public var link: MachineLink?
    var cacheRevision: UUID?
    public var cacheID: UUID { cacheRevision ?? id }

    public init(id: UUID = UUID(), kind: ServiceKind, name: String, local: ServiceAddress? = nil,
                second: ServiceAddress? = nil, isDemo: Bool = false, link: MachineLink? = nil) {
        self.id = id
        self.kind = kind
        self.name = name
        self.local = local
        self.second = second
        self.isDemo = isDemo
        self.link = link
    }
}
