import Foundation

public enum SonarrKeyEntryError: Error, Equatable, Sendable {
    case missingKey
    case invalidKey
    case scanNotConfirmed
    case invalidScannedKey
    case invalidProxyHeaders
}

/// Prepares Sonarr credentials in memory for the connection flow.
public enum SonarrKeyEntry {
    /// Trims a typed or pasted key. An exactly empty field keeps the key from
    /// explicitly supplied existing credentials. When editing, pass the existing
    /// credentials and the complete set of proxy headers for the current connection.
    public static func manual(
        _ input: String,
        editing existing: ServiceCredentials? = nil,
        customHeaders: [String: String] = [:]
    ) throws(SonarrKeyEntryError) -> ServiceCredentials {
        let key: String
        if input.isEmpty {
            guard let existing, case let .apiKey(savedKey) = existing.secret, !savedKey.isEmpty else {
                throw .missingKey
            }
            key = savedKey
        } else {
            key = input.trimmingCharacters(in: .whitespacesAndNewlines)
        }
        guard !key.isEmpty, key.utf8.allSatisfy({ (0x21...0x7E).contains($0) }) else { throw .invalidKey }
        return try credentials(for: key, editing: existing, customHeaders: customHeaders)
    }

    /// Pass the exact candidate the user reviewed, including any edits, and set
    /// `confirmed` only after the user confirms that final value. When editing,
    /// pass the existing credentials and the complete set of current proxy headers.
    public static func scanned(
        _ candidate: String,
        confirmed: Bool,
        editing existing: ServiceCredentials? = nil,
        customHeaders: [String: String] = [:]
    ) throws(SonarrKeyEntryError) -> ServiceCredentials {
        guard confirmed else { throw .scanNotConfirmed }
        guard let format = KeyFormat(.sonarr), candidate.utf8.count == format.length,
              candidate.allSatisfy({ $0.isASCII && $0.isHexDigit }) else { throw .invalidScannedKey }
        return try credentials(for: candidate, editing: existing, customHeaders: customHeaders)
    }

    private static func credentials(
        for key: String,
        editing existing: ServiceCredentials?,
        customHeaders: [String: String]
    ) throws(SonarrKeyEntryError) -> ServiceCredentials {
        let credentials = ServiceCredentials(secret: .apiKey(key), customHeaders: customHeaders)
        guard credentials.hasValidProxyHeaders else { throw .invalidProxyHeaders }
        if let existing {
            let previous = ServiceCredentials(secret: existing.secret, customHeaders: customHeaders)
            guard previous.hasValidProxyHeaders else { throw .invalidProxyHeaders }
        }
        return credentials
    }
}
