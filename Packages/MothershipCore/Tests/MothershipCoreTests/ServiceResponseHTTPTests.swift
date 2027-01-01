import Foundation
import Testing
@testable import MothershipCore

@Suite struct ServiceResponseHTTPTests {
    private func response(status: Int, transmissionHeader: Bool = false) throws -> HTTPURLResponse {
        let http = try #require(HTTPURLResponse(url: URL(string: "https://example.invalid")!, statusCode: status,
                                               httpVersion: nil, headerFields: transmissionHeader ? ["x-transmission-session-id": "id"] : nil))
        return http
    }

    @Test func acceptsOnlySuccessStatusBoundaries() throws {
        #expect(try !response(status: 199).isAccepted(probe: false, challenge: false))
        #expect(try response(status: 200).isAccepted(probe: false, challenge: false))
        #expect(try response(status: 299).isAccepted(probe: false, challenge: false))
        #expect(try !response(status: 300).isAccepted(probe: false, challenge: false))
    }

    @Test func acceptsUnauthorizedOnlyForProbe() throws {
        let http = try response(status: 401)
        #expect(!http.isAccepted(probe: false, challenge: false))
        #expect(http.isAccepted(probe: true, challenge: false))
        #expect(!http.isAccepted(probe: false, challenge: true))
    }

    @Test func acceptsTransmissionConflictOnlyWithHeaderAndProbeOrChallenge() throws {
        let withoutHeader = try response(status: 409)
        #expect(!withoutHeader.isAccepted(probe: true, challenge: false))
        #expect(!withoutHeader.isAccepted(probe: false, challenge: true))

        let withHeader = try response(status: 409, transmissionHeader: true)
        #expect(!withHeader.isAccepted(probe: false, challenge: false))
        #expect(withHeader.isAccepted(probe: true, challenge: false))
        #expect(withHeader.isAccepted(probe: false, challenge: true))
        #expect(withHeader.isAccepted(probe: true, challenge: true))
        #expect(try !response(status: 500, transmissionHeader: true).isAccepted(probe: true, challenge: true))
    }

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
