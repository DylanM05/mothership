import Darwin
import Testing
@testable import MothershipCore

struct TailscaleStatusTests {
    @Test func missingAddressDoesNotCount() {
        #expect(!TailscaleStatus.isTailscale(interface: "utun0", flags: UInt32(IFF_UP), address: nil))
    }

    @Test(arguments: [
        ("utun4", "100.64.0.0", true), ("utun4", "100.127.255.255", true),
        ("utun4", "100.63.255.255", false), ("utun4", "100.128.0.0", false),
        ("utun4", "fd7a:115c:a1e0::1", true), ("utun4", "FD7A:115C:A1E0:0:0:0:0:1", true),
        ("utun4", "fd7a:115c:a1df::1", false), ("utun4", "fd7a:115c:a1e1::1", false),
        ("pdp_ip0", "100.101.102.103", false), ("en0", "fd7a:115c:a1e0::1", false),
        ("utun4", "10.8.0.2", false), ("utun4", "100.064.0.1", false),
        ("utun4", "fd7a:115c:a1e0:not-an-address", false)
    ])
    func onlyAnActiveTunnelWithATailscaleAddressCounts(interface: String, address: String, connected: Bool) {
        #expect(TailscaleStatus.isTailscale(interface: interface, flags: UInt32(IFF_UP), address: address) == connected)
        #expect(!TailscaleStatus.isTailscale(interface: interface, flags: 0, address: address))
    }
}
