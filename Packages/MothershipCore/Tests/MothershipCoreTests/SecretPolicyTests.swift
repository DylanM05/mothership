import Foundation
import Testing
@testable import MothershipCore

struct SecretPolicyTests {
    private func check(_ address: String, sendsSecrets: Bool = true,
                       connected: () -> Bool = { false }) throws(ServiceError) {
        try SecretPolicy.check(ServiceAddress(url: URL(string: address)!),
                               sendsSecrets: sendsSecrets, tailscaleConnected: connected)
    }

    @Test(arguments: ["http://192.168.1.10:8989", "http://nas.local", "https://sonarr.example.com"])
    func allowsHomeAndHTTPS(address: String) throws {
        try check(address)
    }

    @Test(arguments: ["http://sonarr.example.com", "http://8.8.8.8", "http://134744072",
                      "http://010.0.0.1", "http://0x08080808", "http://172.32.0.1",
                      "http://192.168.1.10.example.com", "http://[2001:db8::1]"])
    func publicHTTPBlocksSecretsButAllowsProbes(address: String) throws {
        #expect(throws: ServiceError.unencryptedPublic) { try check(address) }
        try check(address, sendsSecrets: false)
    }

    @Test(arguments: ["http://100.64.0.1:8989", "http://nas.tail1.ts.net:8989",
                      "http://[fd7a:115c:a1e0::1]:8989"])
    func tailscaleRequiresTunnelEvenForProbes(address: String) throws {
        #expect(throws: ServiceError.tailscaleOff) { try check(address) }
        #expect(throws: ServiceError.tailscaleOff) { try check(address, sendsSecrets: false) }
        try check(address, connected: { true })
        try check(address, sendsSecrets: false, connected: { true })
    }

    @Test func tunnelCheckIsLazy() throws {
        var calls = 0
        let connected = { calls += 1; return true }
        try check("https://example.com", connected: connected)
        try check("https://100.64.0.1", connected: connected)
        try check("http://nas.local", connected: connected)
        try check("http://example.com", sendsSecrets: false, connected: connected)
        #expect(throws: ServiceError.unencryptedPublic) { try check("http://example.com", connected: connected) }
        #expect(calls == 0)
        try check("http://100.64.0.1", connected: connected)
        #expect(calls == 1)
    }

    @Test func policyErrorsDoNotExposeAddresses() {
        for host in ["private-marker.example.com", "private-marker.tail1.ts.net"] {
            do {
                try check("http://\(host)")
                Issue.record("Expected policy rejection")
            } catch {
                #expect(!String(describing: error).contains(host))
                #expect(!String(reflecting: error).contains(host))
            }
        }
    }
}
