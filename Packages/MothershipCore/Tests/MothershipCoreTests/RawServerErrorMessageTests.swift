import Foundation
import Testing
@testable import MothershipCore

@Suite struct RawServerErrorMessageTests {
    @Test(arguments: [
        (#"{"message":"Disk full"}"#, "Disk full"),
        (#"{"message":"fallback","errorMessage":"preferred"}"#, "preferred"),
        (#"[{"errorMessage":"Bad path"},{"message":"Try again"}]"#, "Bad path Try again"),
        (#"[{"message":""},{"errorMessage":"","message":"ignored"},{"message":"kept"}]"#, "kept"),
        (#"{"ocs":{"meta":{"message":"Wrapped","errorMessage":"ignored"}},"message":"outer"}"#, "Wrapped"),
        (#"{"ocs":{"meta":{"message":""}},"message":"outer"}"#, "outer"),
        (#"{"errorMessage":"","message":"ignored"}"#, nil),
        (#"{"other":"unknown"}"#, nil),
        (#"[]"#, nil),
        ("<html>oops</html>", nil),
        (#"{"message":42}"#, nil)
    ] as [(String, String?)])
    func extractsRecognizedMessages(body: String, expected: String?) {
        #expect(RawServerErrorMessage.decode(Data(body.utf8)) == expected)
    }
}
