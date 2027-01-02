import Foundation

enum TrustDecision: Equatable {
    case accept
    case untrusted(String)
    case changed(old: String, new: String)
}

enum TrustPolicy {
    /// System trust permits renewals. Otherwise require the approved leaf fingerprint.
    static func decide(systemTrusts: Bool, accepted: String?, actual: String) -> TrustDecision {
        if systemTrusts { return .accept }
        guard !actual.isEmpty, let accepted else { return .untrusted(actual) }
        return accepted == actual ? .accept : .changed(old: accepted, new: actual)
    }

    static func allowsRedirect(from: URL, to: URL) -> Bool {
        guard let source = origin(from), let destination = origin(to) else { return false }
        return source == destination
    }

    /// Redirects replay only safe requests without changing their method or origin.
    static func validateRedirect(_ request: URLRequest, from: URL?, original: ServiceRequest, recheck: () throws -> Void) throws(ServiceError) -> URLRequest {
        guard original.canReplay, (request.httpMethod ?? "GET") == original.method,
              let from, let to = request.url, allowsRedirect(from: from, to: to) else {
            throw .redirectBlocked
        }
        do { try recheck() }
        catch { throw error as? ServiceError ?? .cancelled }
        return request
    }

    private static func origin(_ url: URL) -> (String, String, Int)? {
        guard let parts = try? AddressParser.validatedComponents(url.absoluteString),
              let scheme = parts.scheme?.lowercased(), scheme == "http" || scheme == "https",
              let host = parts.percentEncodedHost, !host.isEmpty else { return nil }
        return (scheme, host.lowercased(), parts.port ?? (scheme == "https" ? 443 : 80))
    }
}
