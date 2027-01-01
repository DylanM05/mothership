import Foundation
import Testing
@testable import MothershipCore

@Suite struct ServiceRequestFormTests {
    @Test func encodesSortedNamesAndValuesInBody() {
        let request = ServiceRequest.form("/api", ["é &": "雪+ /&=", "empty": "", "a": "-._~"])
        #expect(request.body == Data("a=-._~&empty=&%C3%A9%20%26=%E9%9B%AA%2B%20%2F%26%3D".utf8))
        #expect(request.path == "/api" && request.query.isEmpty)
        #expect(request.method == "POST")
        #expect(request.contentType == "application/x-www-form-urlencoded")
        #expect(request.timeout == 60 && request.sendsKey)
        #expect(!request.isReadOnlyRPC && !request.isAction && !request.canReplay)
    }

    @Test func emptyFormAndMethodOverride() {
        let request = ServiceRequest.form("/empty", [:], method: "PUT")
        #expect(request.method == "PUT" && request.path == "/empty")
        #expect(request.body == Data() && request.query.isEmpty)
        #expect(request.contentType == "application/x-www-form-urlencoded" && request.timeout == 60)
    }
}
