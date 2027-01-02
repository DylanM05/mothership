import Foundation

public enum SonarrAddressPreview {
    public static let defaultPort = 8989

    /// Returns the normalized base URL with Sonarr's default port when the parsed
    /// URL uses plain HTTP on a home network or Tailscale address and has no port.
    ///
    /// Returns `nil` for HTTPS, public plain HTTP, or URLs that already specify a port.
    /// Preserves percent-encoded paths and bracketed IPv6 hosts via `URLComponents`.
    public static func suggestedDefaultPortURL(for parsedURL: URL) -> URL? {
        let safety = AddressSafety.classify(parsedURL)
        guard safety == .homeNetwork || safety == .tailscale,
              var components = URLComponents(url: parsedURL, resolvingAgainstBaseURL: false),
              components.scheme?.lowercased() == "http",
              components.port == nil else {
            return nil
        }

        components.port = defaultPort
        return components.url
    }
}
