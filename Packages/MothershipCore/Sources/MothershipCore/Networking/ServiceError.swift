public enum ServiceError: Error, Equatable, Sendable {
    /// Credentials cannot be sent over public plain HTTP.
    case unencryptedPublic
    case tailscaleOff
}
