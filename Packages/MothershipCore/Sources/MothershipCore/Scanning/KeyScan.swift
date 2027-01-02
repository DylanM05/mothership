import CoreGraphics
import CoreVideo
import Foundation
import ImageIO
import Vision

/// Finds a Sonarr API key in text read on the device.
/// Returned values are candidates for manual confirmation only and are never stored or logged.
public struct KeyFormat: Sendable {
    private static let sonarrKeyLength = 32
    // Legacy limit applies after equivalent glyph normalization (`lookalikes`).
    private static let maxCorrections = 6
    private static let maxLines = 128
    private static let maxLineScalars = 1024
    private static let maxWordsPerLine = 16
    private static let maxWrappedContinuations = 3

    /// Expected character count for this key format.
    public let length: Int

    /// Returns a format for services supported by on-device key scanning.
    /// Currently only Sonarr (32 hexadecimal characters) is supported.
    public init?(_ kind: ServiceKind) {
        guard kind == .sonarr else { return nil }
        length = Self.sonarrKeyLength
    }

    /// Extracts candidate keys from OCR lines.
    ///
    /// Returned values are candidates for manual confirmation only; whitespace between
    /// adjacent fragments can make a match ambiguous.
    ///
    /// Extraction rules:
    /// - Only exact supported prefixes (`token=`, `Token=`, `apikey=token=`) strip a label
    ///   and emit a nonmatching `labelBarrier` before a non-empty value, even after a separator.
    ///   Empty label suffixes remain nonmatching words.
    /// - Attached `#` inserts a separator and suppresses text through the next whitespace
    ///   (so patterns such as `Issue #3:token=...` are intentionally ignored).
    /// - Up to 16 retained words are kept per line after hash suppression; separators and label
    ///   barriers do not count toward this cap, and lines exceeding it are dropped.
    /// - Input size, line length, word count, and wrapped-line depth are bounded.
    public func keys(in lines: [String]) -> Set<String> {
        let words = lines.prefix(Self.maxLines).map(Self.words)
        var found = Set<String>()

        for line in words {
            for start in line.indices {
                var joined = ""
                for end in start..<line.endIndex {
                    guard case let .word(word) = line[end] else { break }
                    guard joined.unicodeScalars.count + word.unicodeScalars.count <= length else { break }
                    joined += word
                    if let key = match(joined) { found.insert(key) }
                    if joined.unicodeScalars.count >= length { break }
                }
            }
        }

        // A narrow box wraps a long key across lines. Accept a single-word continuation or one ending
        // at a separator; allow further words after that separator only when the start word carried
        // an explicit supported token prefix.
        for start in words.indices {
            let line = words[start]
            guard case let .word(initial)? = line.last else { continue }
            let hasTokenPrefix = line.dropLast().last == .labelBarrier
            var joined = initial
            for next in words[(start + 1)...].prefix(Self.maxWrappedContinuations) {
                guard case let .word(segment)? = next.first else { break }
                let endsWithBoundary: Bool
                if next.count == 1 {
                    endsWithBoundary = false
                } else if next.count == 2, next[1] == .separator {
                    endsWithBoundary = true
                } else if next.count > 2, next[1] == .separator, hasTokenPrefix {
                    endsWithBoundary = true
                } else {
                    break
                }
                guard joined.unicodeScalars.count + segment.unicodeScalars.count <= length else { break }
                joined += segment
                if let key = match(joined) {
                    found.insert(key)
                }
                if endsWithBoundary { break }
            }
        }

        return found
    }

    /// Many code fonts put a slash through zero. Vision also substitutes visually identical Cyrillic scalars.
    private static let lookalikes: [Unicode.Scalar: Unicode.Scalar] = [
        "\u{00D8}": "0", // Ø -> 0
        "\u{00F8}": "0", // ø -> 0
        "\u{0410}": "A", // А -> A
        "\u{0412}": "B", // В -> B
        "\u{0415}": "E", // Е -> E
        "\u{041A}": "K", // К -> K
        "\u{041C}": "M", // М -> M
        "\u{041D}": "H", // Н -> H
        "\u{041E}": "O", // О -> O
        "\u{0420}": "P", // Р -> P
        "\u{0421}": "C", // С -> C
        "\u{0422}": "T", // Т -> T
        "\u{0425}": "X", // Х -> X
        "\u{0405}": "S", // Ѕ -> S
        "\u{0406}": "I", // І -> I
        "\u{0408}": "J", // Ј -> J
        "\u{0430}": "a", // а -> a
        "\u{0435}": "e", // е -> e
        "\u{043E}": "o", // о -> o
        "\u{0440}": "p", // р -> p
        "\u{0441}": "c", // с -> c
        "\u{0443}": "y", // у -> y
        "\u{0445}": "x", // х -> x
        "\u{0455}": "s", // ѕ -> s
        "\u{0456}": "i", // і -> i
        "\u{0458}": "j"  // ј -> j
    ]

    private enum Token: Equatable {
        case word(String)
        case separator
        case labelBarrier
    }

    private static let separators: Set<Character> = [":", "\"", "'", "<", ">", "&", "?", ",", ";"]
    private static let tokenPrefixes = ["apikey=token=", "token=", "Token="]

    private static let hexFixes: [Unicode.Scalar: Unicode.Scalar] = [
        "O": "0", "o": "0", "Q": "0",
        "I": "1", "l": "1", "i": "1", "|": "1",
        "S": "5", "s": "5",
        "Z": "2", "z": "2",
        "g": "9", "q": "9"
    ]

    private static func tokenSuffix(_ token: String) -> Substring? {
        for prefix in tokenPrefixes where token.hasPrefix(prefix) {
            return token.dropFirst(prefix.count)
        }
        return nil
    }

    private static func words(_ line: String) -> [Token] {
        let bounded = line.unicodeScalars.prefix(maxLineScalars + 1)
        guard bounded.count <= maxLineScalars else { return [] }
        var normalized = String.UnicodeScalarView()
        normalized.reserveCapacity(bounded.count)
        for scalar in bounded {
            normalized.append(lookalikes[scalar] ?? scalar)
        }

        var result: [Token] = []
        var wordCount = 0
        var token = ""
        var suppressHashText = false

        func appendSeparator() {
            if result.last != .separator {
                result.append(.separator)
            }
        }

        func appendLabelBarrier() {
            if result.last != .labelBarrier {
                result.append(.labelBarrier)
            }
        }

        func flushToken() -> Bool {
            guard !token.isEmpty else { return true }
            wordCount += 1
            guard wordCount <= maxWordsPerLine else { return false }
            if let value = tokenSuffix(token) {
                if !value.isEmpty {
                    // Preserve a nonmatching barrier before the labeled value so it cannot join a preceding fragment.
                    appendLabelBarrier()
                    result.append(.word(String(value)))
                } else {
                    // Keep empty label suffixes as nonmatching words so surrounding fragments cannot join.
                    result.append(.word(token))
                }
            } else {
                result.append(.word(token))
            }
            token.removeAll(keepingCapacity: true)
            return true
        }

        for char in String(normalized) {
            if suppressHashText {
                if char.isWhitespace {
                    suppressHashText = false
                }
                continue
            }
            if char == "#" {
                guard flushToken() else { return [] }
                appendSeparator()
                suppressHashText = true
            } else if separators.contains(char) {
                guard flushToken() else { return [] }
                appendSeparator()
            } else if char.isWhitespace {
                guard flushToken() else { return [] }
            } else {
                token.append(char)
            }
        }
        guard flushToken() else { return [] }
        return result
    }

    private func match(_ text: String) -> String? {
        Self.hex(text, expectedLength: length)
    }

    /// Sonarr keys only use lowercase 0-9 and a-f, so a lookalike outside that range is corrected as a digit.
    private static func hex(_ text: String, expectedLength: Int) -> String? {
        let scalars = text.unicodeScalars
        guard scalars.count == expectedLength else { return nil }
        // Services show these keys in lowercase, so a lone capital B is an 8.
        let hasLowercaseHex = scalars.contains { scalar in
            scalar.value == 0x61 || (0x63...0x66).contains(scalar.value)
        }
        var result = String.UnicodeScalarView()
        result.reserveCapacity(expectedLength)
        var corrections = 0
        var hasDigit = false

        for scalar in scalars {
            guard scalar.isASCII else { return nil }
            if let fixed = hexFixes[scalar] {
                corrections += 1
                guard corrections <= maxCorrections else { return nil }
                result.append(fixed)
                hasDigit = true
                continue
            }
            if hasLowercaseHex, scalar == "B" {
                corrections += 1
                guard corrections <= maxCorrections else { return nil }
                result.append("8")
                hasDigit = true
                continue
            }
            let lower: Unicode.Scalar
            if (0x41...0x46).contains(scalar.value), let mapped = Unicode.Scalar(scalar.value + 0x20) {
                lower = mapped
            } else {
                lower = scalar
            }
            let isDigit = (0x30...0x39).contains(lower.value)
            let isLowerHex = (0x61...0x66).contains(lower.value)
            guard isDigit || isLowerHex else { return nil }
            if isDigit { hasDigit = true }
            result.append(lower)
        }

        guard hasDigit else { return nil }
        return String(result)
    }
}

/// Accepts a key candidate only after separate camera frames agree on every character.
/// Vote state is transient, redacted from reflection, and cleared on completion or `reset()`.
/// Any returned candidate is for manual user confirmation only.
public struct KeyVote: Sendable {
    private static let maxNeeded = 64
    private static let maxAllowedKeysPerFrame = 64

    /// Number of agreeing frames required before returning a candidate.
    public let needed: Int
    private let maxWindow: Int
    private let maxKeysPerFrame: Int
    private var recent: [Set<String>] = []

    public init(needed: Int = 4, maxKeysPerFrame: Int = 16) {
        let clampedNeeded = min(max(1, needed), Self.maxNeeded)
        self.needed = clampedNeeded
        self.maxWindow = clampedNeeded * 2
        self.maxKeysPerFrame = min(max(1, maxKeysPerFrame), Self.maxAllowedKeysPerFrame)
    }

    /// Records the candidates seen in a single frame.
    /// Every call ages the window, recording empty or over-limit frames as empty so stale candidates expire.
    /// Returns a candidate only if it is present in the latest frame and `needed` frames agree without a near-tie, then clears vote state.
    public mutating func add(_ keys: Set<String>) -> String? {
        let accepted = keys.count <= maxKeysPerFrame ? keys : []
        recent.append(accepted)
        if recent.count > maxWindow {
            recent.removeFirst(recent.count - maxWindow)
        }
        guard !accepted.isEmpty else { return nil }

        var counts: [String: Int] = [:]
        counts.reserveCapacity(accepted.count)
        for frame in recent {
            for key in frame {
                counts[key, default: 0] += 1
            }
        }

        var bestKey: String?
        var bestCount = 0
        var secondCount = 0
        for (key, count) in counts {
            if count > bestCount {
                secondCount = bestCount
                bestKey = key
                bestCount = count
            } else if count > secondCount {
                secondCount = count
            }
        }

        guard let candidate = bestKey, bestCount >= needed, accepted.contains(candidate) else { return nil }
        // Near ties mean the camera cannot decide between two readings.
        if secondCount * 2 > bestCount { return nil }

        reset()
        return candidate
    }

    /// Clears all buffered frame votes (for example, on cancel or after leaving the scanner).
    public mutating func reset() {
        recent.removeAll(keepingCapacity: false)
    }
}

extension KeyVote: CustomStringConvertible, CustomDebugStringConvertible, CustomReflectable {
    public var description: String { "KeyVote(hidden)" }
    public var debugDescription: String { description }
    public var customMirror: Mirror { Mirror(self, children: []) }
}

/// Runs Vision text recognition strictly on device without language correction, logging, or storage.
public enum KeyReader {
    public enum Failure: Error, Equatable {
        case invalidBuffer
        case invalidRegion
        case recognitionFailed
    }

    private static let fullRegion = CGRect(x: 0, y: 0, width: 1, height: 1)
    private static let maxObservations = 128

    /// Reads text lines from a camera pixel buffer inside `region` (normalized Vision coordinates).
    /// Returns an empty array for invalid input, failed recognition, or a frame without text.
    public static func lines(
        in buffer: CVPixelBuffer,
        orientation: CGImagePropertyOrientation,
        region: CGRect
    ) -> [String] {
        (try? checkedLines(in: buffer, orientation: orientation, region: region)) ?? []
    }

    /// Reads text inside `region` (normalized Vision coordinates).
    /// A successful request with no recognized text returns an empty array.
    public static func checkedLines(
        in buffer: CVPixelBuffer,
        orientation: CGImagePropertyOrientation,
        region: CGRect
    ) throws(Failure) -> [String] {
        try checkedLines(in: buffer, region: region) { request in
            try VNImageRequestHandler(cvPixelBuffer: buffer, orientation: orientation).perform([request])
        }
    }

    private static func clampedRegion(_ region: CGRect) -> CGRect? {
        guard !region.isNull, !region.isInfinite, !region.isEmpty else { return nil }
        let components = [region.origin.x, region.origin.y, region.size.width, region.size.height]
        guard components.allSatisfy(\.isFinite), region.size.width > 0, region.size.height > 0 else { return nil }
        let clipped = region.intersection(fullRegion)
        guard !clipped.isNull, !clipped.isEmpty, clipped.size.width > 0, clipped.size.height > 0 else { return nil }
        return clipped
    }

    static func checkedLines(
        in buffer: CVPixelBuffer,
        region: CGRect,
        perform: (VNRecognizeTextRequest) throws -> Void
    ) throws(Failure) -> [String] {
        guard CVPixelBufferGetWidth(buffer) > 0, CVPixelBufferGetHeight(buffer) > 0 else { throw .invalidBuffer }
        guard let safeRegion = clampedRegion(region) else { throw .invalidRegion }

        let request = VNRecognizeTextRequest()
        request.recognitionLevel = .accurate
        // Language correction would bend a random key toward real words.
        request.usesLanguageCorrection = false
        request.recognitionLanguages = ["en-US"]
        request.regionOfInterest = safeRegion
        do {
            try perform(request)
        } catch {
            throw .recognitionFailed
        }
        // From the top down, so the parts of a wrapped key are in order.
        return (request.results ?? [])
            .sorted { $0.boundingBox.midY > $1.boundingBox.midY }
            .prefix(maxObservations)
            .compactMap { $0.topCandidates(1).first?.string }
    }
}
