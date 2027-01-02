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

    /// Creates a machine link from raw form inputs.
    /// `path` is treated as decoded path text (not percent-encoded) and normalized once.
    /// Nil overrides inherit from the machine, empty overrides disable the slot, and malformed inputs throw.
    /// Override inputs have any query, fragment, and trailing app page segments removed by `AddressParser`.
    public init(machineID: UUID, portInput: String, usesHTTPS: Bool = false, path: String = "",
                ownLocal: String? = nil, ownSecond: String? = nil) throws(AddressProblem) {
        let port = try Self.validatedPort(portInput)
        let trimmedPath = path.trimmingCharacters(in: .whitespacesAndNewlines)
        guard !trimmedPath.unicodeScalars.starts(with: "//".unicodeScalars),
              trimmedPath.range(of: "://", options: .literal) == nil else {
            throw .invalid
        }
        let localOverride = try Self.validatedOverride(ownLocal, port: port)
        let secondOverride = try Self.validatedOverride(ownSecond, port: port)
        self.init(
            machineID: machineID,
            port: port,
            usesHTTPS: usesHTTPS,
            path: path,
            ownLocal: localOverride,
            ownSecond: secondOverride
        )
        try Self.validateDecodedPath(self.path)
        let hasValidPrefix = self.path.isEmpty || (
            self.path.hasPrefix("/")
                && self.path.range(of: "//", options: .literal) == nil
        )
        let reopened = MachineLink(machineID: machineID, port: port, usesHTTPS: usesHTTPS, path: self.path)
        guard hasValidPrefix,
              self.path.trimmingCharacters(in: .whitespacesAndNewlines) == self.path,
              reopened.path == self.path,
              url(host: "localhost") != nil else {
            throw .invalid
        }
    }

    private static let unsafePathScalars: Set<Unicode.Scalar> = ["?", "#", "@", "\\"]

    private static func validatedPort(_ input: String) throws(AddressProblem) -> Int {
        let trimmed = input.trimmingCharacters(in: .whitespacesAndNewlines)
        guard !trimmed.isEmpty,
              trimmed.allSatisfy({ $0.isASCII && $0.isNumber }),
              let port = Int(trimmed),
              (1...65535).contains(port) else {
            throw .invalid
        }
        return port
    }

    private static func validateDecodedPath(_ path: String) throws(AddressProblem) {
        guard !path.unicodeScalars.contains(where: {
            unsafePathScalars.contains($0) || CharacterSet.controlCharacters.contains($0)
        }) else {
            throw .invalid
        }
        let hasDotSegment = path.unicodeScalars
            .split(separator: "/", omittingEmptySubsequences: true)
            .contains { segment in
                let value = String(String.UnicodeScalarView(segment))
                    .trimmingCharacters(in: .whitespacesAndNewlines)
                return value == "." || value == ".."
            }
        guard !hasDotSegment else { throw .invalid }
    }

    private static func validatedOverride(_ input: String?, port: Int) throws(AddressProblem) -> String? {
        guard let input else { return nil }
        let trimmed = input.trimmingCharacters(in: .whitespacesAndNewlines)
        guard !trimmed.isEmpty else { return "" }
        let url = try AddressParser.parse(trimmed)
        guard var parts = URLComponents(url: url, resolvingAgainstBaseURL: false),
              let decodedPath = parts.percentEncodedPath.removingPercentEncoding else {
            throw .invalid
        }
        try validateDecodedPath(decodedPath)
        if !AddressParser.hasExplicitScheme(trimmed), url.scheme == "http", url.port == nil {
            parts.port = port
        }
        guard let result = parts.url else { throw .invalid }
        return result.absoluteString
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

    /// Resolves both slots against `machine` without mutating any connection.
    /// Returns `nil` when `machineID` does not match `machine.id`.
    public func resolved(for machine: Machine) -> MachineLinkPreview? {
        guard machineID == machine.id else { return nil }
        return MachineLinkPreview(
            local: address(override: ownLocal, host: machine.local, previous: nil)?.url,
            second: address(override: ownSecond, host: machine.second, previous: nil)?.url
        )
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

/// Preview of the resolved local and remote URLs for a machine link.
public struct MachineLinkPreview: Equatable, Sendable {
    public let local: URL?
    public let second: URL?

    public init(local: URL?, second: URL?) {
        self.local = local
        self.second = second
    }

    public var hasAddress: Bool {
        local != nil || second != nil
    }
}

/// Result of evaluating raw machine and link form inputs for offline preview.
public struct MachineLinkFormEvaluation: Equatable, Sendable {
    public let localHostEmpty: Bool
    public let remoteHostEmpty: Bool
    public let missingMachineHost: Bool
    public let localHostProblem: AddressProblem?
    public let remoteHostProblem: AddressProblem?
    public let portProblem: AddressProblem?
    public let pathProblem: AddressProblem?
    public let localOverrideProblem: AddressProblem?
    public let remoteOverrideProblem: AddressProblem?
    public let preview: MachineLinkPreview?
    public let missingResolvedAddress: Bool

    /// Constructs `Machine` and `MachineLink` once on the valid fast path; diagnoses fields only on error.
    public static func evaluate(
        machineID: UUID,
        localHost: String,
        remoteHost: String,
        portInput: String,
        usesHTTPS: Bool,
        basePath: String,
        localOverride: String?,
        remoteOverride: String?
    ) -> Self {
        let localHostEmpty = localHost.trimmingCharacters(in: .whitespacesAndNewlines).isEmpty
        let remoteHostEmpty = remoteHost.trimmingCharacters(in: .whitespacesAndNewlines).isEmpty
        let missingMachineHost = localHostEmpty && remoteHostEmpty

        if !missingMachineHost,
           let machine = try? Machine(id: machineID, localInput: localHost, secondInput: remoteHost),
           let link = try? MachineLink(
               machineID: machine.id,
               portInput: portInput,
               usesHTTPS: usesHTTPS,
               path: basePath,
               ownLocal: localOverride,
               ownSecond: remoteOverride
           ) {
            let preview = link.resolved(for: machine)
            return Self(
                localHostEmpty: localHostEmpty,
                remoteHostEmpty: remoteHostEmpty,
                missingMachineHost: false,
                localHostProblem: nil,
                remoteHostProblem: nil,
                portProblem: nil,
                pathProblem: nil,
                localOverrideProblem: nil,
                remoteOverrideProblem: nil,
                preview: preview,
                missingResolvedAddress: preview.map { !$0.hasAddress } ?? false
            )
        }

        let localHostProblem = localHostEmpty ? nil : validate { () throws(AddressProblem) -> Void in
            _ = try Machine(id: machineID, localInput: localHost, secondInput: "")
        }
        let remoteHostProblem = remoteHostEmpty ? nil : validate { () throws(AddressProblem) -> Void in
            _ = try Machine(id: machineID, localInput: "", secondInput: remoteHost)
        }

        let portProblem = validate { () throws(AddressProblem) -> Void in
            _ = try MachineLink(machineID: machineID, portInput: portInput)
        }
        let pathProblem = portProblem == nil ? validate { () throws(AddressProblem) -> Void in
            _ = try MachineLink(machineID: machineID, portInput: portInput, usesHTTPS: usesHTTPS, path: basePath)
        } : nil

        let localOverrideProblem = overrideProblem(
            machineID: machineID,
            portInput: portInput,
            portValid: portProblem == nil,
            input: localOverride,
            isLocal: true
        )
        let remoteOverrideProblem = overrideProblem(
            machineID: machineID,
            portInput: portInput,
            portValid: portProblem == nil,
            input: remoteOverride,
            isLocal: false
        )

        return Self(
            localHostEmpty: localHostEmpty,
            remoteHostEmpty: remoteHostEmpty,
            missingMachineHost: missingMachineHost,
            localHostProblem: localHostProblem,
            remoteHostProblem: remoteHostProblem,
            portProblem: portProblem,
            pathProblem: pathProblem,
            localOverrideProblem: localOverrideProblem,
            remoteOverrideProblem: remoteOverrideProblem,
            preview: nil,
            missingResolvedAddress: false
        )
    }

    private static func overrideProblem(
        machineID: UUID,
        portInput: String,
        portValid: Bool,
        input: String?,
        isLocal: Bool
    ) -> AddressProblem? {
        guard portValid,
              let input,
              !input.trimmingCharacters(in: .whitespacesAndNewlines).isEmpty else {
            return nil
        }
        return validate { () throws(AddressProblem) -> Void in
            _ = try MachineLink(
                machineID: machineID,
                portInput: portInput,
                ownLocal: isLocal ? input : nil,
                ownSecond: isLocal ? nil : input
            )
        }
    }

    private static func validate(_ block: () throws(AddressProblem) -> Void) -> AddressProblem? {
        do {
            try block()
            return nil
        } catch {
            return error
        }
    }
}

extension ServiceConnection {
    mutating func resolve(_ machine: Machine) {
        guard let link, link.machineID == machine.id else { return }
        local = link.address(override: link.ownLocal, host: machine.local, previous: local)
        second = link.address(override: link.ownSecond, host: machine.second, previous: second)
    }
}
