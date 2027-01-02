import Foundation

public enum ServiceError: Error, Equatable, Sendable {
    case unreachable, cancelled, localNetworkBlocked, redirectBlocked
    case certificateUntrusted(fingerprint: String)
    case certificateChanged(old: String, new: String)
    /// Credentials cannot be sent over public plain HTTP.
    case unencryptedPublic
    case tailscaleOff

    static func transportFailure(_ error: any Error) -> ServiceError {
        if let error = error as? ServiceError { return error }
        // This undocumented URLSession diagnostic is a best-effort permission hint.
        let path = (error as NSError).userInfo["_NSURLErrorNWPathKey"].map { "\($0)" } ?? ""
        if path.localizedCaseInsensitiveContains("local network prohibited") { return .localNetworkBlocked }
        if error is CancellationError || (error as? URLError)?.code == .cancelled { return .cancelled }
        return .unreachable
    }
}
