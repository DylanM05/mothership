import CoreGraphics
import CoreText
import CoreVideo
import Foundation
import ImageIO
import Testing
@testable import MothershipCore

@Suite struct KeyScanTests {
    private let sample = "0a1b2c3d4e5f60718293a4b5c6d7e8f9"

    @Test func supportsOnlySonarrFormat() throws {
        let sonarr = try #require(KeyFormat(.sonarr))
        #expect(sonarr.length == 32)
        for kind in ServiceKind.allCases where kind != .sonarr {
            #expect(KeyFormat(kind) == nil, "\(kind)")
        }
    }

    @Test func extractsKeyBesideLabelAndAcrossStraySpaces() throws {
        let format = try #require(KeyFormat(.sonarr))
        #expect(format.keys(in: ["Settings", "API Key: \(sample)"]) == [sample])
        #expect(format.keys(in: ["API Key:\(sample)"]) == [sample])
        #expect(format.keys(in: ["0a1b2c3d 4e5f6071 8293a4b5c6d7e8f9"]) == [sample])
        #expect(format.keys(in: ["https://server.local/api?apikey=token=\(sample)"]) == [sample])
        #expect(format.keys(in: ["token=\(sample)"]) == [sample])
        #expect(format.keys(in: ["Token=\(sample)"]) == [sample])
        #expect(format.keys(in: ["token="]).isEmpty)
        #expect(format.keys(in: ["Token="]).isEmpty)
        let firstHalf = String(sample.prefix(16))
        let secondHalf = String(sample.dropFirst(16))
        // Empty or nonempty token= acts as a nonmatching boundary instead of bridging unrelated fragments.
        #expect(format.keys(in: ["\(firstHalf) token= \(secondHalf)"]).isEmpty)
        #expect(format.keys(in: ["\(firstHalf) Token= \(secondHalf)"]).isEmpty)
        #expect(format.keys(in: ["\(firstHalf) token=", secondHalf]).isEmpty)
        #expect(format.keys(in: [firstHalf + " token=" + secondHalf]).isEmpty)
        #expect(format.keys(in: [firstHalf, "token=" + secondHalf]).isEmpty)
        // Legitimate labeled and wrapped keys remain extractable.
        #expect(format.keys(in: ["token= \(sample)"]) == [sample])
        #expect(format.keys(in: ["token=", firstHalf, secondHalf]) == [sample])
        #expect(format.keys(in: ["token=\(firstHalf)", secondHalf]) == [sample])
        // Only exact token=, Token=, and legacy apikey=token= prefixes strip a label.
        #expect(format.keys(in: ["token=other=\(sample)"]).isEmpty)
        #expect(format.keys(in: ["apikey=token=other=\(sample)"]).isEmpty)
        #expect(format.keys(in: ["/api/token=\(sample)"]).isEmpty)
        #expect(format.keys(in: ["notoken=\(sample)"]).isEmpty)
        #expect(format.keys(in: ["broken=\(sample)"]).isEmpty)
    }

    @Test func respectsHardBoundariesAndURLPathIDs() throws {
        let format = try #require(KeyFormat(.sonarr))
        let firstHalf = String(sample.prefix(16))
        let secondHalf = String(sample.dropFirst(16))
        let part1 = String(sample.prefix(8))
        let part2 = String(sample.dropFirst(8).prefix(8))
        // Hard URL field boundaries must not join fragments on one line or across wrapped lines.
        let hardBoundaries = ["&", "?", "#", ";", ":", ",", "\"", "'", "<", ">"]
        for boundary in hardBoundaries {
            #expect(format.keys(in: ["token=\(firstHalf)\(boundary)\(secondHalf)"]).isEmpty, "\(boundary)")
            #expect(format.keys(in: ["\(firstHalf)\(boundary)", secondHalf]).isEmpty, "\(boundary)")
            #expect(format.keys(in: [firstHalf, "\(boundary)\(secondHalf)"]).isEmpty, "\(boundary)")
            #expect(format.keys(in: [firstHalf, boundary, secondHalf]).isEmpty, "\(boundary)")
            #expect(format.keys(in: [firstHalf, " \(boundary) ", secondHalf]).isEmpty, "\(boundary)")
            // A trailing boundary completes a wrapped key, but an incomplete fragment ending in a boundary stops.
            #expect(format.keys(in: ["token=\(firstHalf)", "\(secondHalf)\(boundary)"]) == [sample], "\(boundary)")
            #expect(format.keys(in: ["token=\(part1)", "\(part2)\(boundary)", secondHalf]).isEmpty, "\(boundary)")
        }
        // Slashes remain non-hex characters inside a token so URL path IDs do not join or burn the word cap.
        #expect(format.keys(in: ["https://server.local/api/\(firstHalf)", secondHalf]).isEmpty)
        #expect(format.keys(in: ["https://server.local/api/\(sample)"]).isEmpty)
        #expect(format.keys(in: ["https://server.local/api/\(firstHalf)/\(secondHalf)"]).isEmpty)
        #expect(format.keys(in: ["https://server.local/api/\(firstHalf)/", secondHalf]).isEmpty)
        #expect(format.keys(in: ["token=\(firstHalf)", "\(secondHalf)/"]).isEmpty)
        #expect(format.keys(in: ["https://server.local/api/a/b/c/d/e/f/g/h/i/j/k/l/m/n/o/p?token=\(sample)"]) == [sample])
        // Only physical punctuation ends a wrapped continuation; label barriers and literal '=' do not.
        #expect(format.keys(in: [firstHalf, "\(secondHalf) token=other"]).isEmpty)
        #expect(format.keys(in: [firstHalf, "\(secondHalf) = Copy"]).isEmpty)
        #expect(format.keys(in: ["token=\(firstHalf)", "\(secondHalf)&other=1"]) == [sample])
        #expect(format.keys(in: ["https://server.local/api?token=\(firstHalf)", "\(secondHalf)&other=1"]) == [sample])
        #expect(format.keys(in: ["token=\(firstHalf)", "\(secondHalf) &other=1"]) == [sample])
        #expect(format.keys(in: ["token=\(firstHalf)", "\(secondHalf) & other=1"]) == [sample])
        // Continuations with extra words after punctuation require an explicit supported token prefix.
        #expect(format.keys(in: ["Reference: \(firstHalf)", "\(secondHalf): Ready"]).isEmpty)
        #expect(format.keys(in: [firstHalf, "\(secondHalf): Ready"]).isEmpty)
        // Raw wraps ending in punctuation with no extra words remain valid.
        #expect(format.keys(in: [firstHalf, "\(secondHalf):"]) == [sample])
        #expect(format.keys(in: ["Reference: \(firstHalf)", "\(secondHalf):"]) == [sample])
        #expect(format.keys(in: ["token=\(part1)", "\(part2)&other=1", secondHalf]).isEmpty)
        #expect(format.keys(in: ["token=\(firstHalf)", "\(secondHalf) Copy&other=1"]).isEmpty)
        #expect(format.keys(in: ["token=\(firstHalf)", "\(secondHalf) Copy"]).isEmpty)
        #expect(format.keys(in: ["token=\(firstHalf)", "\(secondHalf) Copy&"]).isEmpty)
        #expect(format.keys(in: ["https://server.local/api?token=\(firstHalf)&other=\(secondHalf)"]).isEmpty)
        #expect(format.keys(in: ["https://server.local/api?token=\(sample)&other=1"]) == [sample])
        #expect(format.keys(in: ["https://server.local/api?token=\(sample)#fragment"]) == [sample])
        #expect(format.keys(in: ["token=\(firstHalf) \(secondHalf)"]) == [sample])
        // Separators alone do not count against the word-per-line limit.
        let separatedWithKey = "a: b: c: d: e: f: g: h: i: j: k: l: m: n: o: \(sample)"
        #expect(format.keys(in: [separatedWithKey]) == [sample])
    }

    @Test func ignoresAttachedHashTextAndPreservesSpacedHeadings() throws {
        let format = try #require(KeyFormat(.sonarr))
        let alt = "1b2c3d4e5f60718293a4b5c6d7e8f90a"
        let firstHalf = String(sample.prefix(16))
        let secondHalf = String(sample.dropFirst(16))
        // Attached '#' text through the next whitespace is ignored uniformly while keeping a separator.
        #expect(format.keys(in: ["https://server.local/api?token=other#\(sample)"]).isEmpty)
        #expect(format.keys(in: ["https://server.local/api#\(sample)"]).isEmpty)
        #expect(format.keys(in: ["https://server.local/api #\(sample)"]).isEmpty)
        #expect(format.keys(in: ["https://server.local/api?#\(sample)"]).isEmpty)
        #expect(format.keys(in: ["https://server.local/api?token=other #\(sample)"]).isEmpty)
        #expect(format.keys(in: ["token=other #\(sample)"]).isEmpty)
        #expect(format.keys(in: ["https://server.local/api?token=other#\(firstHalf)", secondHalf]).isEmpty)
        #expect(format.keys(in: ["https://server.local/api?token=\(firstHalf)", "\(secondHalf)#other"]) == [sample])
        #expect(format.keys(in: ["https://host/api", "#\(sample)"]).isEmpty)
        #expect(format.keys(in: ["token=other", "#\(firstHalf)", secondHalf]).isEmpty)
        #expect(format.keys(in: ["#\(sample)"]).isEmpty)
        #expect(format.keys(in: ["Note #\(sample)"]).isEmpty)
        #expect(format.keys(in: ["#\(firstHalf)", secondHalf]).isEmpty)
        #expect(format.keys(in: ["Note #\(firstHalf)", secondHalf]).isEmpty)
        #expect(format.keys(in: ["# API Key: \(sample)"]) == [sample])
        #expect(format.keys(in: ["Help & Support # API Key: \(sample)"]) == [sample])
        #expect(format.keys(in: ["Help? # API Key: \(sample)"]) == [sample])
        #expect(format.keys(in: ["https://server.local/api?token=other # API Key: \(sample)"]) == [sample])
        #expect(format.keys(in: ["token=other # API Key: \(sample)"]) == [sample])
        #expect(format.keys(in: ["Issue #3 token=\(sample)"]) == [sample])
        #expect(format.keys(in: ["Issue#3 token=\(sample)"]) == [sample])
        #expect(format.keys(in: ["Issue #3:token=\(sample)"]).isEmpty)
        #expect(format.keys(in: ["\(firstHalf) # \(secondHalf)"]).isEmpty)
        #expect(format.keys(in: ["\(sample)#fragment \(alt)"]) == [sample, alt])
        #expect(format.keys(in: ["token=\(firstHalf)", "\(secondHalf)#fragment \(alt)"]) == [sample, alt])
    }

    @Test func appliesOCRCorrectionsWithinLimit() throws {
        let format = try #require(KeyFormat(.sonarr))
        // O/o/Q -> 0, I/l/i/| -> 1, S/s -> 5, Z/z -> 2, g/q -> 9, lone B -> 8 in lowercase key.
        #expect(format.keys(in: ["Oa1b2c3d4e5f6O7l8293a4b5c6d7e8f9"]) == [sample])
        #expect(format.keys(in: ["0a1B2c3d4e5f60718293a4b5c6d7e8f9"]) == ["0a182c3d4e5f60718293a4b5c6d7e8f9"])
        #expect(format.keys(in: ["0a1b2c3d4e5f6Q7|8z93a4b5c6d7e8fq"]) == ["0a1b2c3d4e5f60718293a4b5c6d7e8f9"])
        // All-uppercase hex preserves B as b.
        #expect(format.keys(in: [sample.uppercased()]) == [sample])
        // Slashed zero and Cyrillic homoglyphs are normalized.
        let homoglyphs = sample
            .replacingOccurrences(of: "0", with: "\u{00D8}")
            .replacingOccurrences(of: "c", with: "\u{0441}")
            .replacingOccurrences(of: "e", with: "\u{0435}")
        #expect(format.keys(in: [homoglyphs]) == [sample])
        // Seven corrections exceed the maximum of six.
        let tooManyFixes = "Oa1b2c3d4eOf6O7l8Z93a4b5c6d7eSfQ"
        #expect(format.keys(in: [tooManyFixes]).isEmpty)
    }

    @Test func rejectsMalformedLengthAllLettersAndInvalidUnicode() throws {
        let format = try #require(KeyFormat(.sonarr))
        #expect(format.keys(in: [String(sample.dropLast()), sample + "0", "Show the API key in settings"]).isEmpty)
        #expect(format.keys(in: [String(repeating: "a", count: 32)]).isEmpty)
        #expect(format.keys(in: [String(repeating: "f", count: 32)]).isEmpty)
        // Combining marks, ligatures, emoji, and non-ASCII characters must not crash or fabricate a key.
        let combining = "a\u{0301}" + String(sample.dropFirst())
        let emoji = "🔑" + String(sample.dropFirst())
        let germanSharp = "ß" + String(sample.dropFirst())
        let dottedCapitalI = "İ" + String(sample.dropFirst())
        let zalgo = "0" + String(repeating: "\u{0301}", count: 2000) + String(sample.dropFirst())
        #expect(format.keys(in: [combining, emoji, germanSharp, dottedCapitalI, zalgo]).isEmpty)
    }

    @Test func reconstructsWrappedLines() throws {
        let format = try #require(KeyFormat(.sonarr))
        #expect(format.keys(in: [String(sample.prefix(20)), String(sample.dropFirst(20))]) == [sample])
        #expect(format.keys(in: [
            "API Key: " + String(sample.prefix(8)),
            String(sample.dropFirst(8).prefix(8)),
            String(sample.dropFirst(16).prefix(8)),
            String(sample.dropFirst(24))
        ]) == [sample])
        // Truncated wrapped key must not match.
        #expect(format.keys(in: ["API Key", String(sample.prefix(20)), "Done"]).isEmpty)
        // Multi-word line breaks continuation joining.
        #expect(format.keys(in: [
            String(sample.prefix(20)),
            String(sample.dropFirst(20)) + " Copy"
        ]).isEmpty)
    }

    @Test func boundsInputLinesAndWords() throws {
        let format = try #require(KeyFormat(.sonarr))
        // Key placed beyond the 128-line cap is ignored.
        var manyLines = Array(repeating: "Noise", count: 128)
        manyLines.append(sample)
        #expect(format.keys(in: manyLines).isEmpty)
        // Key placed beyond the 16-word-per-line cap is ignored.
        let wideLine = (Array(repeating: "w", count: 16) + [sample]).joined(separator: " ")
        #expect(format.keys(in: [wideLine]).isEmpty)
        // Suppressed hash IDs do not count toward the 16 retained words per line.
        let sixteenRetainedAfterHash = (["Issue", "#123"] + Array(repeating: "w", count: 14) + [sample]).joined(separator: " ")
        #expect(format.keys(in: [sixteenRetainedAfterHash]) == [sample])
        let seventeenRetainedAfterHash = (["Issue", "#123"] + Array(repeating: "w", count: 15) + [sample]).joined(separator: " ")
        #expect(format.keys(in: [seventeenRetainedAfterHash]).isEmpty)
        // Line exceeding the 16-word cap must not truncate trailing words and bridge into the next line.
        let firstHalf = String(sample.prefix(16))
        let secondHalf = String(sample.dropFirst(16))
        let truncatedBridgeLine = (Array(repeating: "w", count: 15) + [firstHalf, "trailing"]).joined(separator: " ")
        #expect(format.keys(in: [truncatedBridgeLine, secondHalf]).isEmpty)
        let overLimitMiddle = Array(repeating: "w", count: 17).joined(separator: " ")
        #expect(format.keys(in: [firstHalf, overLimitMiddle, secondHalf]).isEmpty)
        // Oversized line with leading padding is rejected instead of truncating a prefix into a key.
        let oversized = String(repeating: "x", count: 2048) + " " + sample
        #expect(format.keys(in: [oversized]).isEmpty)
        let truncatedToken = String(repeating: " ", count: 992) + sample + "0"
        #expect(format.keys(in: [truncatedToken]).isEmpty)
    }

    @Test func votesRequireFourAgreeingFramesAndRejectNearTies() {
        var vote = KeyVote()
        #expect(vote.needed == 4)
        let alt = "1b2c3d4e5f60718293a4b5c6d7e8f90a"

        #expect(vote.add([sample]) == nil)
        #expect(vote.add([]) == nil)
        #expect(vote.add([sample]) == nil)
        #expect(vote.add([sample]) == nil)
        #expect(vote.add([sample]) == sample)

        // Completion clears transient state, so a single new frame does not re-emit.
        #expect(vote.add([sample]) == nil)

        // Near-tie (4 vs 3) is rejected as ambiguous.
        var tied = KeyVote()
        for _ in 0..<3 {
            #expect(tied.add([sample]) == nil)
            #expect(tied.add([alt]) == nil)
        }
        #expect(tied.add([sample]) == nil)

        // Clear majority (4 vs 2) is accepted.
        var clear = KeyVote()
        #expect(clear.add([alt]) == nil)
        #expect(clear.add([alt]) == nil)
        #expect(clear.add([sample]) == nil)
        #expect(clear.add([sample]) == nil)
        #expect(clear.add([sample]) == nil)
        #expect(clear.add([sample]) == sample)

        // Overly noisy frame exceeding maxKeysPerFrame is ignored.
        var noisy = KeyVote(needed: 2, maxKeysPerFrame: 2)
        #expect(noisy.add([sample, alt, "2c3d4e5f60718293a4b5c6d7e8f90a1b"]) == nil)
        #expect(noisy.add([sample]) == nil)
        #expect(noisy.add([sample]) == sample)
    }

    @Test func votesAgeOutAcrossBlankAndNoisyFramesAndRequireCurrentFrameWinner() {
        let alt = "1b2c3d4e5f60718293a4b5c6d7e8f90a"
        let third = "2c3d4e5f60718293a4b5c6d7e8f90a1b"
        let overlimit: Set<String> = [sample, alt, third]

        // 3 A then many blank/noisy frames ages out stale A votes: 1 A is nil, 3 more A accepts.
        var aging = KeyVote(needed: 4, maxKeysPerFrame: 2)
        for _ in 0..<3 {
            #expect(aging.add([sample]) == nil)
        }
        for _ in 0..<4 {
            #expect(aging.add([]) == nil)
            #expect(aging.add(overlimit) == nil)
        }
        #expect(aging.add([sample]) == nil)
        #expect(aging.add([sample]) == nil)
        #expect(aging.add([sample]) == nil)
        #expect(aging.add([sample]) == sample)

        // Singleton sequence B A A A B B A A C must not emit A on frame C.
        var sequence = KeyVote(needed: 4)
        for key in [alt, sample, sample, sample, alt, alt, sample, sample, third] {
            #expect(sequence.add([key]) == nil)
        }
    }

    @Test func voteResetAndRedactedReflection() {
        var vote = KeyVote(needed: 4)
        #expect(vote.add([sample]) == nil)
        #expect(vote.add([sample]) == nil)

        var dumped = ""
        dump(vote, to: &dumped)
        for text in ["\(vote)", String(reflecting: vote), dumped] {
            #expect(!text.contains(sample))
            #expect(!text.contains("recent"))
        }
        #expect(Mirror(reflecting: vote).children.isEmpty)

        // Explicit reset simulates cancellation.
        vote.reset()
        #expect(vote.add([sample]) == nil)
        #expect(vote.add([sample]) == nil)
        #expect(vote.add([sample]) == nil)
        #expect(vote.add([sample]) == sample)
    }

    @Test func readerHandlesInvalidRegionSafely() throws {
        let buffer = try makePixelBuffer(width: 64, height: 64)
        let invalidRegions: [CGRect] = [
            .zero,
            .null,
            .infinite,
            CGRect(x: 2, y: 2, width: 1, height: 1),
            CGRect(x: 0, y: 0, width: -0.5, height: 0.5),
            CGRect(x: CGFloat.nan, y: 0, width: 1, height: 1)
        ]
        for region in invalidRegions {
            #expect(KeyReader.lines(in: buffer, orientation: .up, region: region).isEmpty)
            #expect(throws: KeyReader.Failure.invalidRegion) {
                try KeyReader.checkedLines(in: buffer, orientation: .up, region: region)
            }
        }
    }

    @Test func readerDistinguishesRecognitionFailureFromNoText() throws {
        let buffer = try makePixelBuffer(width: 64, height: 64)
        let region = CGRect(x: 0, y: 0, width: 1, height: 1)
        let lines = try KeyReader.checkedLines(in: buffer, region: region) { _ in }
        #expect(lines.isEmpty)

        #expect(throws: KeyReader.Failure.recognitionFailed) {
            try KeyReader.checkedLines(in: buffer, region: region) { _ in
                throw NSError(domain: "TestRecognition", code: 1, userInfo: [NSLocalizedDescriptionKey: "Synthetic Vision error"])
            }
        }
    }

    @Test func readerPerformsOneConfiguredRequestWithClippedRegion() throws {
        let buffer = try makePixelBuffer(width: 64, height: 64)
        let region = CGRect(x: -0.25, y: 0.25, width: 0.75, height: 1)
        var calls = 0

        _ = try KeyReader.checkedLines(in: buffer, region: region) { request in
            calls += 1
            #expect(request.regionOfInterest == CGRect(x: 0, y: 0.25, width: 0.5, height: 0.75))
            #expect(request.recognitionLevel == .accurate)
            #expect(!request.usesLanguageCorrection)
            #expect(request.recognitionLanguages == ["en-US"])
        }

        #expect(calls == 1)
    }

    @Test func readerReturnsNoLinesForPaintedBlankFrame() throws {
        let buffer = try makeRenderedKeyBuffer(text: "")
        let lines = try KeyReader.checkedLines(in: buffer, orientation: .up, region: CGRect(x: 0, y: 0, width: 1, height: 1))
        #expect(lines.isEmpty)
    }

    @Test func readerExtractsRenderedSonarrKeyFromPixelBuffer() throws {
        let buffer = try makeRenderedKeyBuffer(text: "API Key " + sample)
        let lines = try KeyReader.checkedLines(in: buffer, orientation: .up, region: CGRect(x: 0, y: 0, width: 1, height: 1))
        let format = try #require(KeyFormat(.sonarr))
        #expect(format.keys(in: lines) == [sample])
    }

    @Test func readerExtractsRenderedSonarrKeyThroughLegacyLines() throws {
        let buffer = try makeRenderedKeyBuffer(text: "API Key " + sample)
        let lines = KeyReader.lines(in: buffer, orientation: .up, region: CGRect(x: 0, y: 0, width: 1, height: 1))
        let format = try #require(KeyFormat(.sonarr))
        #expect(format.keys(in: lines) == [sample])
    }

    private func makePixelBuffer(width: Int, height: Int) throws -> CVPixelBuffer {
        var buffer: CVPixelBuffer?
        let status = CVPixelBufferCreate(
            kCFAllocatorDefault,
            width,
            height,
            kCVPixelFormatType_32BGRA,
            [
                kCVPixelBufferCGImageCompatibilityKey: true,
                kCVPixelBufferCGBitmapContextCompatibilityKey: true
            ] as CFDictionary,
            &buffer
        )
        #expect(status == kCVReturnSuccess)
        return try #require(buffer)
    }

    private func makeRenderedKeyBuffer(text: String) throws -> CVPixelBuffer {
        let width = 1400
        let height = 120
        let buffer = try makePixelBuffer(width: width, height: height)
        CVPixelBufferLockBaseAddress(buffer, [])
        defer { CVPixelBufferUnlockBaseAddress(buffer, []) }

        let baseAddress = try #require(CVPixelBufferGetBaseAddress(buffer))
        let bytesPerRow = CVPixelBufferGetBytesPerRow(buffer)
        let bitmapInfo = CGImageAlphaInfo.premultipliedFirst.rawValue | CGBitmapInfo.byteOrder32Little.rawValue
        let context = try #require(CGContext(
            data: baseAddress,
            width: width,
            height: height,
            bitsPerComponent: 8,
            bytesPerRow: bytesPerRow,
            space: CGColorSpaceCreateDeviceRGB(),
            bitmapInfo: bitmapInfo
        ))
        context.setFillColor(CGColor(red: 0.12, green: 0.13, blue: 0.15, alpha: 1))
        context.fill(CGRect(x: 0, y: 0, width: width, height: height))

        let attributes: CFDictionary = [
            kCTFontAttributeName: CTFontCreateWithName("Menlo" as CFString, 26, nil),
            kCTForegroundColorAttributeName: CGColor(red: 0.9, green: 0.9, blue: 0.9, alpha: 1)
        ] as CFDictionary
        let attributed = try #require(CFAttributedStringCreate(nil, text as CFString, attributes))
        let line = CTLineCreateWithAttributedString(attributed)
        context.textPosition = CGPoint(x: 30, y: 50)
        CTLineDraw(line, context)
        return buffer
    }
}
