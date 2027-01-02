import Foundation

enum ServerErrorDetail {
    static func message(
        in data: Data, status: Int, request: URLRequest,
        hasSessionHeader: Bool, credentials: ServiceCredentials
    ) -> String {
        let fallback = "HTTP \(status)"
        guard !request.suppressesServerErrorDetail(hasSessionHeader: hasSessionHeader),
              let raw = RawServerErrorMessage.decode(data) else { return fallback }

        let scrubbed = SecretScrubber.scrub(raw)
        let redacted = credentials.redact(raw)
        // Overlapping redactions can leave fragments of a credential visible.
        guard scrubbed == raw || redacted == raw else { return fallback }
        return scrubbed == raw ? redacted : scrubbed
    }
}
