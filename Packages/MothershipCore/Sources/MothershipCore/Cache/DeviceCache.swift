import Foundation

/// Local library data and artwork for offline viewing. Never store credentials here.
/// Supply a dedicated, trusted local cache directory as the root.
public actor DeviceCache {
    public enum CacheError: Error, Equatable, Sendable {
        case invalidName, unavailable
    }

    #if os(iOS)
    private static let writing: Data.WritingOptions = [.atomic, .completeFileProtection]
    #else
    private static let writing: Data.WritingOptions = .atomic
    #endif

    private let root: URL
    private let limit: Int
    private var writes = 0
    private var retired: Set<UUID> = []

    public init(root: URL, limit: Int = 300 << 20) {
        self.root = root
        self.limit = max(0, limit)
    }

    public func store<T: Encodable & Sendable>(_ value: T, as name: String, connection: UUID) throws {
        guard !retired.contains(connection), !Task.isCancelled else { throw ServiceError.cancelled }
        guard valid(name) else { throw CacheError.invalidName }
        let encoded: Data
        do { encoded = try JSONEncoder().encode(value) }
        catch { throw CacheError.unavailable }
        try storeData(encoded, name: name, connection: connection)
    }

    public func load<T: Decodable & Sendable>(_ type: T.Type, name: String, connection: UUID) -> T? {
        data(name, connection: connection).flatMap { try? JSONDecoder().decode(T.self, from: $0) }
    }

    public func data(_ name: String, connection: UUID) -> Data? {
        guard !retired.contains(connection), valid(name), safeFolder(connection),
              !isSymbolicLink(file(name, connection)),
              let bytes = try? Data(contentsOf: file(name, connection)) else { return nil }
        try? FileManager.default.setAttributes([.modificationDate: Date()], ofItemAtPath: file(name, connection).path)
        return bytes
    }

    public func storeData(_ data: Data, name: String, connection: UUID) throws {
        guard !retired.contains(connection), !Task.isCancelled else { throw ServiceError.cancelled }
        guard valid(name) else { throw CacheError.invalidName }
        do {
            guard safeFolder(connection) else { throw CacheError.unavailable }
            try FileManager.default.createDirectory(at: folder(connection), withIntermediateDirectories: true)
            guard safeFolder(connection), !isSymbolicLink(file(name, connection)) else { throw CacheError.unavailable }
            try data.write(to: file(name, connection), options: Self.writing)
        } catch { throw CacheError.unavailable }
        writes += 1
        if writes % 100 == 0 { trim() }
    }

    func retire(_ id: UUID) throws {
        retired.insert(id)
        try removeAll(connection: id)
    }

    public func removeAll(connection: UUID) throws {
        do {
            let directory = folder(connection)
            guard FileManager.default.fileExists(atPath: directory.path) || isSymbolicLink(directory) else { return }
            try FileManager.default.removeItem(at: directory)
        } catch { throw CacheError.unavailable }
    }

    /// Deletes least recently used files until the cache fits its size limit.
    func trim() {
        let keys: Set<URLResourceKey> = [.fileSizeKey, .contentModificationDateKey, .isRegularFileKey, .isSymbolicLinkKey]
        let directories = (try? FileManager.default.contentsOfDirectory(at: root, includingPropertiesForKeys: nil)) ?? []
        let candidates = directories.filter {
            UUID(uuidString: $0.lastPathComponent) != nil && !isSymbolicLink($0)
        }.flatMap {
            (try? FileManager.default.contentsOfDirectory(at: $0, includingPropertiesForKeys: Array(keys))) ?? []
        }
        let files = candidates.compactMap { file -> (url: URL, size: Int, used: Date)? in
                guard let values = try? file.resourceValues(forKeys: keys),
                      values.isRegularFile == true, values.isSymbolicLink != true else { return nil }
                return (file, values.fileSize ?? 0, values.contentModificationDate ?? .distantPast)
            }
            .sorted { $0.used == $1.used ? $0.url.path < $1.url.path : $0.used < $1.used }
        var total = files.reduce(0) { $0 + $1.size }
        for file in files where total > limit {
            if (try? FileManager.default.removeItem(at: file.url)) != nil { total -= file.size }
        }
    }

    private func valid(_ name: String) -> Bool {
        !name.isEmpty && name != "." && name != ".." && !name.contains("/") && !name.contains("\\") && !name.contains("\0")
    }

    private func isSymbolicLink(_ url: URL) -> Bool {
        (try? FileManager.default.attributesOfItem(atPath: url.path)[.type] as? FileAttributeType) == .typeSymbolicLink
    }

    private func safeFolder(_ connection: UUID) -> Bool { !isSymbolicLink(folder(connection)) }
    private func folder(_ connection: UUID) -> URL { root.appending(path: connection.uuidString) }
    private func file(_ name: String, _ connection: UUID) -> URL { folder(connection).appending(path: name) }
}
