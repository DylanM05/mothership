import Foundation
import Testing
@testable import MothershipCore

struct ServiceSessionConfigurationTests {
    @Test func serviceSettings() {
        let configuration = URLSessionConfiguration.service()
        #expect(!configuration.httpShouldSetCookies)
        #expect(configuration.httpCookieStorage == nil)
        #expect(configuration.urlCache == nil)
        #expect(configuration.urlCredentialStorage == nil)
        #expect(configuration.connectionProxyDictionary?.isEmpty == true)
        #expect(configuration.tlsMinimumSupportedProtocolVersion == .TLSv12)
        #expect(!configuration.waitsForConnectivity)
    }

    @Test func instancesAreIndependent() {
        let first = URLSessionConfiguration.service()
        let second = URLSessionConfiguration.service()
        #expect(first !== second)
        first.httpShouldSetCookies = true
        first.connectionProxyDictionary = ["test": "value"]
        #expect(!second.httpShouldSetCookies)
        #expect(second.connectionProxyDictionary?.isEmpty == true)
    }
}
