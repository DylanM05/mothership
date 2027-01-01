import Foundation

extension URLRequest {
    /// Whether server error detail must be hidden. Permitted detail still requires secret scrubbing.
    func suppressesServerErrorDetail(hasSessionHeader: Bool) -> Bool {
        guard !hasSessionHeader else { return true }
        guard let url, let components = URLComponents(url: url, resolvingAgainstBaseURL: false),
              let path = components.percentEncodedPath.removingPercentEncoding else { return true }

        let segments = path.split(separator: "/").map { $0.lowercased() }
        let sensitive: Set<String> = ["config", "applications", "indexer", "indexerproxy", "downloadclient",
                                      "notification", "importlist", "metadata", "search", "auth"]
        if !sensitive.isDisjoint(with: segments) { return true }
        guard httpBody != nil || httpBodyStream != nil else { return false }

        let rawPath = components.percentEncodedPath
        guard !rawPath.contains("//"), !segments.contains("."), !segments.contains("..") else { return true }
        let rawSegments = rawPath.split(separator: "/")
        let versionedAPI = zip(rawSegments, rawSegments.dropFirst()).contains { api, version in
            api == "api" && version.first == "v" && !version.dropFirst().isEmpty &&
                version.dropFirst().utf8.allSatisfy { (48...57).contains($0) }
        }
        return !versionedAPI
    }
}
