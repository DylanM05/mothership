import Foundation

/// Removes credentials and links that may contain secrets from service messages.
enum SecretScrubber {
    private static let patterns: [(NSRegularExpression, String)] = [
        (try! NSRegularExpression(pattern: #"(?i)magnet:\?[^\s"<>]+"#), "magnet:•••"),
        (try! NSRegularExpression(pattern: #"(://)[^/?#\s"<>]*@"#), "$1•••@"),
    ]
    private static let queryName = try! NSRegularExpression(pattern: #"[?&]([a-zA-Z0-9_%]+)="#)
    private static let sensitive: Set<String> = [
        "apikey", "api_key", "passkey", "authkey", "rsskey", "accesstoken", "access_token",
        "token", "key", "secret", "password", "passwd", "auth", "r"
    ]
    private static let valueEnd = CharacterSet.whitespacesAndNewlines.union(CharacterSet(charactersIn: #"&"<>"#))

    static func scrub(_ text: String) -> String {
        let cleaned = patterns.reduce(text) { result, rule in
            rule.0.stringByReplacingMatches(
                in: result, range: NSRange(result.startIndex..., in: result), withTemplate: rule.1
            )
        }
        // Decode only names. Decoding the entire message could turn escaped data into delimiters.
        let source = cleaned as NSString
        var output = ""
        var cursor = 0
        for match in queryName.matches(in: cleaned, range: NSRange(location: 0, length: source.length)) {
            guard match.range.location >= cursor,
                  let name = source.substring(with: match.range(at: 1)).removingPercentEncoding,
                  sensitive.contains(name.lowercased()) else { continue }
            let start = NSMaxRange(match.range)
            let rest = NSRange(location: start, length: source.length - start)
            let end = source.rangeOfCharacter(from: valueEnd, range: rest).location
            guard end != start, start < source.length else { continue }
            output += source.substring(with: NSRange(location: cursor, length: start - cursor)) + "•••"
            cursor = end == NSNotFound ? source.length : end
        }
        return cursor == 0 ? cleaned : output + source.substring(from: cursor)
    }
}
