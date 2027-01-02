import Foundation
import Network

/// A computer the user runs services on. Services point at it, so an address only has to be typed or changed once.
public struct Machine: Identifiable, Codable, Hashable, Sendable {
    public let id: UUID
    public var name: String
    /// Host only, without a port.
    public var local: String?
    /// Usually Tailscale, but any domain works.
    public var second: String?

    public init(id: UUID = UUID(), name: String, local: String?, second: String?) {
        self.id = id
        self.name = name
        self.local = local
        self.second = second
    }

    /// Creates a machine from raw form inputs, storing host names only.
    public init(id: UUID = UUID(), name: String = "", localInput: String = "", secondInput: String = "") throws(AddressProblem) {
        let local = try Self.optionalHost(from: localInput)
        let second = try Self.optionalHost(from: secondInput)
        guard let first = local ?? second else { throw .empty }
        let trimmedName = name.trimmingCharacters(in: .whitespacesAndNewlines)
        self.init(id: id, name: trimmedName.isEmpty ? first : trimmedName, local: local, second: second)
    }

    /// Parses a host or pasted service URL and returns only the host for storage.
    public static func host(from text: String) throws(AddressProblem) -> String {
        let url = try AddressParser.parse(text)
        guard let host = URLComponents(url: url, resolvingAgainstBaseURL: false)?.encodedHost,
              !host.isEmpty else {
            throw .invalid
        }
        return host
    }

    private static func optionalHost(from text: String) throws(AddressProblem) -> String? {
        let trimmed = text.trimmingCharacters(in: .whitespacesAndNewlines)
        guard !trimmed.isEmpty else { return nil }
        return try host(from: trimmed)
    }
}

/// Editable fields for creating or updating a machine without touching stored state until save succeeds.
public struct MachineFormModel: Equatable, Sendable {
    public let id: UUID
    public var name: String
    public var local: String
    public var second: String

    public init(machine: Machine? = nil) {
        self.id = machine?.id ?? UUID()
        self.name = machine?.name ?? ""
        self.local = machine?.local ?? ""
        self.second = machine?.second ?? ""
    }

    public func save() throws(AddressProblem) -> Machine {
        try Machine(id: id, name: name, localInput: local, secondInput: second)
    }
}

/// Where a service lives on a machine.
public struct MachineLink: Codable, Hashable, Sendable {
    public var machineID: UUID
    public var port: Int
    public var usesHTTPS: Bool
    public var path: String
    /// This service's own address in place of the machine's. Nil follows the machine, and empty means it has none.
    public var ownLocal: String?
    public var ownSecond: String?

    public init(machineID: UUID, port: Int, usesHTTPS: Bool = false, path: String = "",
                ownLocal: String? = nil, ownSecond: String? = nil) {
        self.ownLocal = ownLocal
        self.ownSecond = ownSecond
        self.machineID = machineID
        self.port = port
        self.usesHTTPS = usesHTTPS
        let parts = path.trimmingCharacters(in: .whitespacesAndNewlines).split(separator: "/")
        self.path = parts.isEmpty ? "" : "/" + parts.joined(separator: "/")
    }

    func url(host: String) -> URL? {
        let scheme = usesHTTPS ? "https" : "http"
        guard (1...65535).contains(port), path.isEmpty || path.hasPrefix("/"),
              var parts = Self.components("\(scheme)://\(host):\(port)"),
              parts.port == port, parts.path.isEmpty else { return nil }
        parts.path = path
        return parts.url
    }

    private static func components(_ text: String) -> URLComponents? {
        guard let parts = URLComponents(string: text, encodingInvalidCharacters: false),
              let scheme = parts.scheme?.lowercased(), scheme == "http" || scheme == "https",
              let host = parts.host, !host.isEmpty, parts.user == nil, parts.password == nil,
              parts.query == nil, parts.fragment == nil else { return nil }
        if host.hasPrefix("[") {
            guard host.hasSuffix("]"), IPv6Address(String(host.dropFirst().dropLast())) != nil else { return nil }
        } else if host.contains(where: { $0.isWhitespace || ":/?#@\\".contains($0) }) {
            return nil
        }
        if let source = parts.string, let range = parts.rangeOfHost, source[range.upperBound...].hasPrefix(":") {
            guard let port = parts.port, (1...65535).contains(port) else { return nil }
        }
        return parts
    }

    fileprivate func address(override: String?, host: String?, previous: ServiceAddress?) -> ServiceAddress? {
        let destination: URL?
        if let override {
            destination = Self.components(override)?.url
        } else {
            destination = host.flatMap(url)
        }
        guard let destination else { return nil }
        return previous?.url == destination ? previous : ServiceAddress(url: destination)
    }
}

extension ServiceConnection {
    mutating func resolve(_ machine: Machine) {
        guard let link, link.machineID == machine.id else { return }
        local = link.address(override: link.ownLocal, host: machine.local, previous: local)
        second = link.address(override: link.ownSecond, host: machine.second, previous: second)
    }
}
