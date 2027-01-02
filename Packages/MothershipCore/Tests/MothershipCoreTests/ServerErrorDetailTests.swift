import Foundation
import Testing
@testable import MothershipCore

@Suite struct ServerErrorDetailTests {
    private let credentials = ServiceCredentials(
        secret: .password(user: "alice", password: "known-password"),
        customHeaders: ["Authorization": "Bearer proxy-secret"]
    )

    private func detail(
        _ body: String, path: String = "/public", session: Bool = false,
        credentials: ServiceCredentials? = nil
    ) -> String {
        ServerErrorDetail.message(
            in: Data(body.utf8), status: 500,
            request: URLRequest(url: URL(string: "https://example.invalid\(path)")!),
            hasSessionHeader: session, credentials: credentials ?? self.credentials
        )
    }

    @Test func suppressesSensitiveResponses() {
        #expect(detail(#"{"message":"private"}"#, path: "/api/v3/config") == "HTTP 500")
        #expect(detail(#"{"message":"private"}"#, session: true) == "HTTP 500")
    }

    @Test func scrubsURLSecrets() {
        #expect(detail(#"{"message":"https://user:pass@host/?token=unknown-secret"}"#)
                == "https://•••@host/?token=•••")
    }

    @Test func redactsKnownCredentials() {
        #expect(detail(#"{"message":"alice known-password proxy-secret"}"#) == "••• ••• •••")
    }

    @Test func fallsBackWhenRedactionsOverlap() {
        let shortName = ServiceCredentials(secret: .password(user: "ken", password: "unrelated"))
        #expect(detail(#"{"message":"https://host/?token=unknown-secret"}"#, credentials: shortName) == "HTTP 500")
        let partialValue = ServiceCredentials(secret: .apiKey("alpha&tail"))
        #expect(detail(#"{"message":"https://host/?token=alpha&tail"}"#, credentials: partialValue) == "HTTP 500")
    }

    @Test func preservesOrdinaryMessagesAndFallsBackForUnknownBodies() {
        #expect(detail(#"{"message":"Disk full"}"#) == "Disk full")
        #expect(detail(#"{"other":"unknown"}"#) == "HTTP 500")
    }
}
