/// Checks address and tunnel requirements before a request is sent. Callers must
/// also verify service identity and address approval, and enforce the decision
/// in their transport.
enum SecretPolicy {
    static func check(_ address: ServiceAddress, sendsSecrets: Bool,
                      tailscaleConnected: () -> Bool) throws(ServiceError) {
        switch AddressSafety.classify(address.url) {
        case .encrypted, .homeNetwork: return
        case .tailscale:
            // Carriers reuse this range, so the tunnel must be connected.
            if !tailscaleConnected() { throw .tailscaleOff }
        case .publicPlain:
            if sendsSecrets { throw .unencryptedPublic }
        }
    }
}
