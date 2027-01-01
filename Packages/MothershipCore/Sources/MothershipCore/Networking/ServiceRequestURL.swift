import Foundation

extension ServiceRequest {
    /// Builds a request for a validated base address. The transport must check policy before sending.
    func urlRequest(for address: ServiceAddress) -> URLRequest? {
        guard var parts = URLComponents(url: address.url, resolvingAgainstBaseURL: false),
              let scheme = parts.scheme?.lowercased(), ["http", "https"].contains(scheme),
              let host = parts.host, !host.isEmpty,
              path.hasPrefix("/"), !path.contains("\\"),
              !path.split(separator: "/").contains(where: { $0 == "." || $0 == ".." }) else { return nil }

        var requestPath = URLComponents()
        requestPath.path = path
        let prefix = parts.percentEncodedPath.hasSuffix("/") ? String(parts.percentEncodedPath.dropLast()) : parts.percentEncodedPath
        parts.percentEncodedPath = prefix + requestPath.percentEncodedPath
        parts.user = nil
        parts.password = nil
        parts.queryItems = query.isEmpty ? nil : query
        parts.fragment = nil
        if !query.isEmpty {
            parts.percentEncodedQuery = parts.percentEncodedQuery?.replacingOccurrences(of: "+", with: "%2B")
        }
        guard let url = parts.url else { return nil }
        var result = URLRequest(url: url, timeoutInterval: timeout)
        result.httpMethod = method
        result.httpBody = body
        result.setValue("application/json", forHTTPHeaderField: "Accept")
        if body != nil { result.setValue(contentType, forHTTPHeaderField: "Content-Type") }
        return result
    }
}
