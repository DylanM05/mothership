import Foundation

public enum ServiceSecret: Codable, Equatable, Sendable {
    case apiKey(String)
    case password(user: String, password: String)
}

public struct ServiceCredentials: Codable, Equatable, Sendable {
    public var secret: ServiceSecret
    public var customHeaders: [String: String]
    // Kept with the secret in Keychain. An older record without a binding must be reviewed once.
    var approved: ApprovedDestinations?

    private static let reservedHeaders: Set<String> = [
        "host", "content-length", "transfer-encoding", "connection", "cookie", "set-cookie",
        "x-api-key", "x-plex-token", "x-emby-token", "x-transmission-session-id", "x-ftl-sid"
    ]

    private static func authorizationToken(_ value: String) -> String? {
        let fields = value.split(separator: " ", maxSplits: 1)
        guard fields.count == 2 else { return nil }
        return fields[1].trimmingCharacters(in: .whitespaces)
    }

    var hasValidProxyHeaders: Bool {
        guard !customHeaders.isEmpty else { return true }
        var used = Set<String>()
        let basic = secret.basicToken
        let normalized = secret.value.trimmingCharacters(in: .whitespaces)
        for (name, value) in customHeaders {
            let field = name.lowercased()
            guard !name.isEmpty, name.allSatisfy({ $0.isASCII && ($0.isLetter || $0.isNumber || "-_".contains($0)) }),
                  !Self.reservedHeaders.contains(field), used.insert(field).inserted,
                  value.rangeOfCharacter(from: .controlCharacters) == nil else { return false }

            // A proxy may use its own Authorization header before the service is identified.
            let trimmed = value.trimmingCharacters(in: .whitespaces)
            let token = Self.authorizationToken(trimmed) ?? trimmed
            if trimmed == normalized || token == normalized || token == basic {
                return false
            }
        }
        return true
    }

    public init(secret: ServiceSecret, customHeaders: [String: String] = [:]) {
        self.secret = secret
        self.customHeaders = customHeaders
    }
}

private extension ServiceSecret {
    var value: String {
        switch self {
        case .apiKey(let key): key
        case .password(_, let password): password
        }
    }

    var basicToken: String {
        let user: String
        switch self {
        case .apiKey: user = ""
        case .password(let name, _): user = name
        }
        return Data("\(user):\(value)".utf8).base64EncodedString()
    }
}

extension ServiceSecret: CustomStringConvertible, CustomDebugStringConvertible, CustomReflectable {
    public var description: String { "ServiceSecret(hidden)" }
    public var debugDescription: String { description }
    public var customMirror: Mirror { Mirror(self, children: []) }
}

extension ServiceCredentials: CustomStringConvertible, CustomDebugStringConvertible, CustomReflectable {
    public var description: String { "ServiceCredentials(hidden)" }
    public var debugDescription: String { description }
    public var customMirror: Mirror { Mirror(self, children: []) }

    /// Removes known credential values from server messages.
    func redact(_ text: String) -> String {
        var secrets = Array(customHeaders.values) + [secret.value, secret.basicToken]
        if case .password(let user, _) = secret { secrets.append(user) }
        for (name, value) in customHeaders where ["authorization", "proxy-authorization"].contains(name.lowercased()) {
            if let token = Self.authorizationToken(value) { secrets.append(token) }
        }
        let values = Array(Set(secrets.filter { !$0.isEmpty }))
        var matches = values.compactMap { value in text.range(of: value).map { (value, $0) } }
        guard !matches.isEmpty else { return text }
        var result = ""
        var cursor = text.startIndex
        while let index = matches.indices.min(by: { matches[$0].1.lowerBound < matches[$1].1.lowerBound }) {
            let (value, match) = matches[index]
            if match.lowerBound >= cursor {
                result.append(contentsOf: text[cursor..<match.lowerBound])
                result.append("•••")
            }
            cursor = max(cursor, match.upperBound)
            let next = text.unicodeScalars.index(after: match.lowerBound)
            if next < text.endIndex, let range = text.range(of: value, range: next..<text.endIndex) {
                matches[index] = (value, range)
            } else {
                matches.remove(at: index)
            }
        }
        result.append(contentsOf: text[cursor...])
        return result
    }
}

struct ApprovedDestinations: Codable, Equatable, Sendable {
    let kind: ServiceKind
    let local: ServiceAddress?
    let second: ServiceAddress?

    init(_ connection: ServiceConnection) {
        kind = connection.kind
        local = connection.local
        second = connection.second
    }

    func filter(_ connection: ServiceConnection) -> ServiceConnection {
        var allowed = connection
        if connection.kind != kind || local != connection.local { allowed.local = nil }
        if connection.kind != kind || second != connection.second { allowed.second = nil }
        return allowed
    }
}
