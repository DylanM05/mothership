import Foundation
import MothershipCore
import Testing

struct AddressSafetyTests {
    @Test(arguments: [
        ("https://nas", AddressSafety.encrypted), ("http://100.64.0.1:8989", .tailscale),
        ("http://100.127.255.255", .tailscale), ("http://100.63.255.255", .publicPlain),
        ("http://100.128.0.1", .publicPlain), ("http://nas.tail1.ts.net", .tailscale),
        ("http://ts.net", .publicPlain), ("http://evilts.net", .publicPlain),
        ("http://192.168.1.10", .homeNetwork), ("http://nas", .homeNetwork),
        ("http://nas.local", .homeNetwork), ("http://172.16.0.1", .homeNetwork),
        ("http://172.31.255.255", .homeNetwork), ("http://172.32.0.1", .publicPlain),
        ("http://[fe80::1]", .homeNetwork), ("http://127.0.0.1", .homeNetwork),
        ("http://[fd7a:115c:a1e0::1]", .tailscale), ("http://[fd7a:115c:a1df::1]", .homeNetwork),
        ("http://[::1]", .homeNetwork), ("http://[fc00::1]", .homeNetwork),
        ("http://[fdff::1]", .homeNetwork), ("http://[fe90::1]", .homeNetwork),
        ("http://[febf::1]", .homeNetwork), ("http://[fec0::1]", .publicPlain),
        ("http://[2001:db8::1]", .publicPlain), ("http://[::ffff:192.168.1.1]", .publicPlain),
        ("https://[nas]", .publicPlain), ("https://[::1]", .encrypted),
        ("http://[fc0::1]", .publicPlain), ("http://[abc]", .publicPlain),
        ("http://[0:0:0:0:0:0:0:1]", .homeNetwork), ("http://[fd7a:115c:a1e0:0:0:0:0:1]", .tailscale),
        ("http://010.0.0.1", .publicPlain), ("http://192.168.1", .publicPlain),
        ("https://bücher.example", .encrypted), ("https://nas.local.", .encrypted),
        ("http://nas.home.arpa", .homeNetwork), ("http://nas.local.example", .publicPlain),
        ("ftp://nas", .publicPlain), ("relative/path", .publicPlain), ("http://123", .publicPlain),
        ("http://nas..local", .publicPlain), ("https:///path", .publicPlain)
    ])
    func classifies(address: String, expected: AddressSafety) throws {
        let url = try #require(URL(string: address))
        #expect(AddressSafety.classify(url) == expected)
    }
}
