import Foundation

/// Removes credentials and links that may contain secrets from service messages.
enum SecretScrubber {
    private static let patterns: [(NSRegularExpression, String)] = [
        (try! NSRegularExpression(pattern: #"(?i)magnet:\?[^\s"<>]+"#), "magnet:•••"),
        (try! NSRegularExpression(pattern: #"(://)[^/?#\s"<>]*@"#), "$1•••@"),
        (try! NSRegularExpression(pattern: #"(?i)([?&](?:api_?key|passkey|authkey|rsskey|access_?token|token|key|secret|password|passwd|auth|r)=)[^&\s"<>]+"#), "$1•••")
    ]

    static func scrub(_ text: String) -> String {
        patterns.reduce(text) { result, rule in
            rule.0.stringByReplacingMatches(
                in: result, range: NSRange(result.startIndex..., in: result), withTemplate: rule.1
            )
        }
    }
}
