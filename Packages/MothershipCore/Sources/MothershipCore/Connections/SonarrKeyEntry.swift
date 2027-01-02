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
    /// explicitly supplied existing credentials. Pass the complete set of desired
    /// proxy headers, or an empty dictionary if the connection should have none.
    /// Pass the existing credentials when editing.
    public static func manual(
        _ input: String,
        editing existing: ServiceCredentials? = nil,
        customHeaders: [String: String]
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
    /// `confirmed` only after the user confirms that final value. Pass the complete
    /// set of desired proxy headers, or an empty dictionary if the connection
    /// should have none. Pass the existing credentials when editing.
    public static func scanned(
        _ candidate: String,
        confirmed: Bool,
        editing existing: ServiceCredentials? = nil,
        customHeaders: [String: String]
    ) throws(SonarrKeyEntryError) -> ServiceCredentials {
        guard confirmed else { throw .scanNotConfirmed }
        guard isSonarrKey(candidate) else { throw .invalidScannedKey }
        return try credentials(for: candidate, editing: existing, customHeaders: customHeaders)
    }

    private static func isSonarrKey(_ key: String) -> Bool {
        guard let format = KeyFormat(.sonarr), key.utf8.count == format.length else { return false }
        return key.allSatisfy { $0.isASCII && $0.isHexDigit }
    }

    private static func credentials(
        for key: String,
        editing existing: ServiceCredentials?,
        customHeaders: [String: String]
    ) throws(SonarrKeyEntryError) -> ServiceCredentials {
        let credentials = ServiceCredentials(secret: .apiKey(key), customHeaders: customHeaders)
        guard hasValidProxyHeaders(credentials) else { throw .invalidProxyHeaders }
        guard let existing else { return credentials }
        if case let .apiKey(previousKey) = existing.secret, previousKey.utf8.elementsEqual(key.utf8) {
            return credentials
        }
        let previous = ServiceCredentials(secret: existing.secret, customHeaders: customHeaders)
        guard hasValidProxyHeaders(previous) else { throw .invalidProxyHeaders }
        return credentials
    }

    private static func hasValidProxyHeaders(_ credentials: ServiceCredentials) -> Bool {
        guard credentials.hasValidProxyHeaders else { return false }
        guard case let .apiKey(key) = credentials.secret, isSonarrKey(key) else { return true }
        return !credentials.customHeaders.contains { name, value in
            name.range(of: key, options: .literal) != nil || value.range(of: key, options: .literal) != nil
        }
    }
}
