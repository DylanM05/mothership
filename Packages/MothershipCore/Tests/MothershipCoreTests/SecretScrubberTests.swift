import Testing
@testable import MothershipCore

struct SecretScrubberTests {
    @Test func scrubsServiceMessageSecrets() {
        let input = #"Failed http://alice:pw123@tracker.invalid/dl?api_key=AAA&r=BBB; Bad magnet:?xt=urn:btih:CCCC Tried https://idx.invalid?authkey=DDD&passkey=EEE"#
        let result = SecretScrubber.scrub(input)
        #expect(result == "Failed http://•••@tracker.invalid/dl?api_key=•••&r=••• Bad magnet:••• Tried https://idx.invalid?authkey=•••&passkey=•••")
    }

    @Test func scrubsUserinfoWithinAuthority() {
        #expect(SecretScrubber.scrub("1.https://user:pw@host") == "1.https://•••@host")
        #expect(SecretScrubber.scrub("https://user:@host https://user@host") == "https://•••@host https://•••@host")
        #expect(SecretScrubber.scrub("https://host?email=user@example.com") == "https://host?email=user@example.com")
        #expect(SecretScrubber.scrub("https://user:pa'ss@host") == "https://•••@host")
        #expect(SecretScrubber.scrub("https://user:pa@ss@host") == "https://•••@host")
        #expect(SecretScrubber.scrub("https://alice:secret&key=other@tracker.invalid/path") == "https://•••@tracker.invalid/path")
        #expect(SecretScrubber.scrub("https://host?token=pa'ss") == "https://host?token=•••")
        #expect(SecretScrubber.scrub("magnet:?xt=pa'ss") == "magnet:•••")
    }

    @Test func handlesCaseAndPreservesOrdinaryText() {
        #expect(SecretScrubber.scrub("hello https://example.invalid/path?name=value&Access_Token=abc") == "hello https://example.invalid/path?name=value&Access_Token=•••")
        #expect(SecretScrubber.scrub("MAGNET:?xt=urn:btih:abc") == "magnet:•••")
        #expect(SecretScrubber.scrub("https://tracker.invalid/?token=magnet:?xt=urn:btih:abc&dn=private") == "https://tracker.invalid/?token=•••")
        #expect(SecretScrubber.scrub("ordinary text") == "ordinary text")
    }

    @Test func handlesLongMalformedScheme() {
        let input = String(repeating: "a", count: 100_000) + ":/ missing delimiter"
        #expect(SecretScrubber.scrub(input) == input)
    }

    @Test func decodesOnlyQueryNamesOnce() {
        let message = "🔗 ?next=a%26token%3Dpublic&t%6Fken=private&label=rock%26roll"
        #expect(SecretScrubber.scrub(message) == "🔗 ?next=a%26token%3Dpublic&t%6Fken=•••&label=rock%26roll")
        #expect(SecretScrubber.scrub("?api%5Fkey=x&%74oken=y ?TOKEN=z") == "?api%5Fkey=•••&%74oken=••• ?TOKEN=•••")
        #expect(SecretScrubber.scrub("?bad%ZZ=x&%2574oken=y&key=") == "?bad%ZZ=x&%2574oken=y&key=")
        #expect(SecretScrubber.scrub("?next=https://host/?token=x&k=y") == "?next=https://host/?token=•••&k=y")
    }
}
