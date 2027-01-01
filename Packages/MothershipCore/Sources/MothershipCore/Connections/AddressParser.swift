import Foundation
import Network

public enum AddressProblem: Error, Equatable, Sendable {
    case empty, invalid, unsupportedScheme, containsPassword
}

public enum AddressParser {
    private static let pages: Set<String> = [
        "series", "movie", "artist", "add", "calendar", "activity", "wanted",
        "settings", "system", "login", "index.php"
    ]

    /// Extracts a service base URL. Callers still need to check whether credentials can be sent.
    public static func parse(_ text: String) throws(AddressProblem) -> URL {
        let trimmed = text.trimmingCharacters(in: .whitespacesAndNewlines)
        guard !trimmed.isEmpty else { throw .empty }
        let base = String(trimmed.unicodeScalars.prefix { $0 != "?" && $0 != "#" })
        guard !trimmed.contains(where: \.isWhitespace), !trimmed.contains("\\"),
              base.range(of: #"%(?![0-9A-Fa-f]{2})"#, options: .regularExpression) == nil else {
            throw .invalid
        }

        let hasScheme = base.range(of: #"^[A-Za-z][A-Za-z0-9+.-]*://"#, options: .regularExpression) != nil
        let address = hasScheme ? base : "http://" + base
        guard var parts = URLComponents(string: address),
              let host = parts.host?.lowercased(), !host.isEmpty else { throw .invalid }
        guard parts.user == nil, parts.password == nil else { throw .containsPassword }
        if host.hasPrefix("[") {
            guard host.hasSuffix("]"), IPv6Address(String(host.dropFirst().dropLast())) != nil else {
                throw .invalid
            }
        }

        // Foundation reports nil for both a missing port and an overflowing one.
        guard let source = parts.string, let hostRange = parts.rangeOfHost else { throw .invalid }
        if source[hostRange.upperBound...].hasPrefix(":") {
            guard let port = parts.port, (1...65535).contains(port) else { throw .invalid }
        }

        let scheme = hasScheme ? parts.scheme?.lowercased() : (isHomeHost(host) ? "http" : "https")
        guard scheme == "http" || scheme == "https" else { throw .unsupportedScheme }
        parts.scheme = scheme
        parts.host = host
        let kept = parts.percentEncodedPath.split(separator: "/").prefix { segment in
            guard let decoded = String(segment).removingPercentEncoding else { return true }
            return !pages.contains(decoded.lowercased())
        }
        parts.percentEncodedPath = kept.isEmpty ? "" : "/" + kept.joined(separator: "/")
        guard let url = parts.url else { throw .invalid }
        return url
    }

    private static func isHomeHost(_ host: String) -> Bool {
        !host.contains(".") || host.contains(":") || host.allSatisfy { $0.isNumber || $0 == "." }
            || [".local", ".lan", ".home.arpa", ".ts.net"].contains { host.hasSuffix($0) }
    }

    /// Keeps the full page path for an explicit HTTP or HTTPS bookmark.
    public static func bookmark(_ text: String) throws(AddressProblem) -> URL {
        let value = text.trimmingCharacters(in: .whitespacesAndNewlines)
        guard let parts = URLComponents(string: value), parts.query == nil, parts.fragment == nil,
              parts.scheme == "https" || parts.scheme == "http", !value.contains("\\"),
              !parts.path.contains("@"), !parts.path.contains("?"), let url = parts.url else { throw .invalid }
        _ = try parse(value)
        return url
    }
}
