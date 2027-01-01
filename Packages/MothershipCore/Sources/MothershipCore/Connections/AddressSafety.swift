import Foundation
import Network

/// Classifies the URL alone. A Tailscale address still requires a connected tunnel,
/// and the caller must verify the service before sharing credentials.
public enum AddressSafety: Equatable, Sendable {
    case encrypted
    case tailscale
    case homeNetwork
    case publicPlain

    public static func classify(_ url: URL) -> AddressSafety {
        guard let parts = URLComponents(url: url, resolvingAgainstBaseURL: false),
              let host = parts.encodedHost?.lowercased(), !host.isEmpty else { return .publicPlain }
        let scheme = parts.scheme?.lowercased()
        guard scheme == "http" || scheme == "https" else { return .publicPlain }

        if host.hasPrefix("[") {
            guard host.hasSuffix("]"), let address = IPv6Address(String(host.dropFirst().dropLast())) else {
                return .publicPlain
            }
            return scheme == "https" ? .encrypted : classifyIPv6(address)
        }
        if scheme == "https" { return .encrypted }
        if let ip = ipv4(host) { return classifyIPv4(ip) }
        guard validName(host) else { return .publicPlain }
        if host.hasSuffix(".ts.net") { return .tailscale }
        if [".local", ".lan", ".home.arpa", ".internal"].contains(where: host.hasSuffix) { return .homeNetwork }
        return !host.contains(".") && host.first?.isLetter == true ? .homeNetwork : .publicPlain
    }

    static func isTailscale(_ ip: [UInt8]) -> Bool {
        ip.count == 4 && ip[0] == 100 && (64...127).contains(ip[1])
    }

    static func isTailscale(_ address: IPv6Address) -> Bool {
        address.rawValue.starts(with: [0xfd, 0x7a, 0x11, 0x5c, 0xa1, 0xe0])
    }

    /// Require canonical dotted decimal so ambiguous numeric hosts stay untrusted.
    static func ipv4(_ text: String) -> [UInt8]? {
        guard text.first?.isNumber == true else { return nil }
        let parts = text.split(separator: ".", maxSplits: 4, omittingEmptySubsequences: false)
        guard parts.count == 4 else { return nil }
        let bytes = parts.compactMap { part in UInt8(part).flatMap { String($0) == part ? $0 : nil } }
        return bytes.count == 4 ? bytes : nil
    }

    private static func validName(_ host: String) -> Bool {
        let labels = host.split(separator: ".", omittingEmptySubsequences: false)
        guard !labels.isEmpty, host.utf8.count <= 253 else { return false }
        return labels.allSatisfy { label in
            !label.isEmpty && label.utf8.count <= 63 && label.first != "-" && label.last != "-"
                && label.allSatisfy { $0.isASCII && ($0.isLetter || $0.isNumber || $0 == "-") }
        }
    }

    private static func classifyIPv4(_ ip: [UInt8]) -> AddressSafety {
        if isTailscale(ip) { return .tailscale }
        switch (ip[0], ip[1]) {
        case (10, _), (127, _), (192, 168), (169, 254), (172, 16...31): return .homeNetwork
        default: return .publicPlain
        }
    }

    private static func classifyIPv6(_ address: IPv6Address) -> AddressSafety {
        if address.isLoopback || address.isLinkLocal { return .homeNetwork }

        // Match the Tailscale /48 before the broader unique-local range fc00::/7.
        if isTailscale(address) { return .tailscale }
        return address.rawValue[0] & 0xfe == 0xfc ? .homeNetwork : .publicPlain
    }
}
