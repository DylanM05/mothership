import Darwin
import Network

public enum TailscaleStatus {
    /// A matching active tunnel is a hint of connectivity, not proof of service identity.
    /// Verify the service before sharing credentials.
    public static func isConnected() -> Bool {
        var first: UnsafeMutablePointer<ifaddrs>?
        guard getifaddrs(&first) == 0, let first else { return false }
        defer { freeifaddrs(first) }
        for pointer in sequence(first: first, next: { $0.pointee.ifa_next }) {
            let entry = pointer.pointee
            guard let name = entry.ifa_name, let address = entry.ifa_addr else { continue }
            if isTailscale(interface: String(cString: name), flags: entry.ifa_flags, address: numericHost(address)) {
                return true
            }
        }
        return false
    }

    static func isTailscale(interface: String, flags: UInt32, address: @autoclosure () -> String?) -> Bool {
        guard flags & UInt32(IFF_UP) != 0, interface.hasPrefix("utun"), let ip = address() else { return false }
        if ip.contains(":") { return IPv6Address(ip).map(AddressSafety.isTailscale) == true }
        return AddressSafety.ipv4(ip).map(AddressSafety.isTailscale) == true
    }

    private static func numericHost(_ address: UnsafePointer<sockaddr>) -> String? {
        let family = Int32(address.pointee.sa_family)
        guard family == AF_INET || family == AF_INET6 else { return nil }
        var text = [CChar](repeating: 0, count: Int(NI_MAXHOST))
        guard getnameinfo(address, socklen_t(address.pointee.sa_len), &text, socklen_t(text.count),
                          nil, 0, NI_NUMERICHOST) == 0 else { return nil }
        return text.withUnsafeBufferPointer { buffer in
            buffer.baseAddress.map { String(cString: $0) }
        }
    }
}
