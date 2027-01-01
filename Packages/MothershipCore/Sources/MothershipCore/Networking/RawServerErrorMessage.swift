import Foundation

/// Extracts unredacted server text. Suppress sensitive responses before decoding,
/// scrub the result before display, and never log the raw text.
enum RawServerErrorMessage {
    static func decode(_ data: Data) -> String? {
        struct Problem: Decodable { let message: String?; let errorMessage: String? }
        struct Wrapped: Decodable { struct OCS: Decodable { let meta: Problem }; let ocs: OCS }
        let decoder = JSONDecoder()
        if let text = (try? decoder.decode(Wrapped.self, from: data))?.ocs.meta.message, !text.isEmpty { return text }
        let problems = (try? decoder.decode([Problem].self, from: data))
            ?? (try? decoder.decode(Problem.self, from: data)).map { [$0] } ?? []
        let texts = problems.compactMap { $0.errorMessage ?? $0.message }.filter { !$0.isEmpty }
        return texts.isEmpty ? nil : texts.joined(separator: " ")
    }
}
