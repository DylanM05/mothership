import Foundation
import Testing
@testable import MothershipCore

@Suite struct ServiceResponseHTTPTests {
    @Test func normalizesHeadersAndPreservesBinaryData() throws {
        let http = try #require(HTTPURLResponse(url: URL(string: "https://example.invalid/path")!, statusCode: 201,
                                               httpVersion: nil, headerFields: ["X-Mixed-Case": "Value", "Content-Type": "application/octet-stream"]))
        let data = Data([0x00, 0xff, 0x80, 0x01])
        let response = ServiceResponse(http: http, data: data)

        #expect(response.status == 201)
        #expect(response.headers == ["x-mixed-case": "Value", "content-type": "application/octet-stream"])
        #expect(response.data == data)
    }

    @Test func preservesEmptyBodyAndAcceptedProbeStatus() throws {
        let http = try #require(HTTPURLResponse(url: URL(string: "https://example.invalid")!, statusCode: 401,
                                               httpVersion: nil, headerFields: nil))
        let response = ServiceResponse(http: http, data: Data())

        #expect(response.status == 401)
        #expect(response.headers.isEmpty)
        #expect(response.data.isEmpty)
    }
}
