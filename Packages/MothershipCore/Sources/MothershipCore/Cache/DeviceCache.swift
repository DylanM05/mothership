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
    private var usage: Int?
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
        guard let bytes = read(name, connection: connection),
              let value = try? JSONDecoder().decode(T.self, from: bytes) else { return nil }
        touch(name, connection: connection)
        return value
    }

    public func data(_ name: String, connection: UUID) -> Data? {
        guard let bytes = read(name, connection: connection) else { return nil }
        touch(name, connection: connection)
        return bytes
    }

    private func read(_ name: String, connection: UUID) -> Data? {
        guard !retired.contains(connection), valid(name), safeFolder(connection),
              !isSymbolicLink(file(name, connection)) else { return nil }
        return try? Data(contentsOf: file(name, connection))
    }

    private func touch(_ name: String, connection: UUID) {
        try? FileManager.default.setAttributes([.modificationDate: Date()], ofItemAtPath: file(name, connection).path)
    }

    public func storeData(_ data: Data, name: String, connection: UUID) throws {
        guard !retired.contains(connection), !Task.isCancelled else { throw ServiceError.cancelled }
        guard valid(name) else { throw CacheError.invalidName }
        guard data.count <= limit else { throw CacheError.unavailable }
        do {
            guard safeFolder(connection) else { throw CacheError.unavailable }
            try FileManager.default.createDirectory(at: folder(connection), withIntermediateDirectories: true)
            guard safeFolder(connection), !isSymbolicLink(file(name, connection)) else { throw CacheError.unavailable }
            if usage == nil { usage = try scanAndTrim() }
            try data.write(to: file(name, connection), options: Self.writing)
            let (upperBound, overflow) = (usage ?? 0).addingReportingOverflow(data.count)
            usage = overflow ? Int.max : upperBound
            if overflow || upperBound > limit { usage = try scanAndTrim() }
        } catch {
            usage = nil
            throw CacheError.unavailable
        }
    }

    func retire(_ id: UUID) throws {
        retired.insert(id)
        try removeAll(connection: id)
    }

    public func removeAll(connection: UUID) throws {
        do {
            try FileManager.default.removeItem(at: folder(connection))
        } catch {
            let error = error as NSError
            guard error.domain == NSCocoaErrorDomain && error.code == NSFileNoSuchFileError else {
                throw CacheError.unavailable
            }
        }
    }

    /// Reconciles the conservative usage estimate and evicts least recently used files.
    private func scanAndTrim() throws -> Int {
        let manager = FileManager.default
        let keys: Set<URLResourceKey> = [.fileSizeKey, .contentModificationDateKey, .isRegularFileKey, .isSymbolicLinkKey]
        let directories: [URL]
        do {
            directories = try manager.contentsOfDirectory(at: root, includingPropertiesForKeys: nil)
        } catch {
            let error = error as NSError
            if error.domain == NSCocoaErrorDomain && (error.code == NSFileNoSuchFileError || error.code == NSFileReadNoSuchFileError) { return 0 }
            throw error
        }
        var files: [(url: URL, size: Int, used: Date)] = []
        for directory in directories where UUID(uuidString: directory.lastPathComponent) != nil && !isSymbolicLink(directory) {
            for file in try manager.contentsOfDirectory(at: directory, includingPropertiesForKeys: Array(keys)) {
                let values = try file.resourceValues(forKeys: keys)
                guard values.isRegularFile == true, values.isSymbolicLink != true else { continue }
                files.append((file, values.fileSize ?? 0, values.contentModificationDate ?? .distantPast))
            }
        }
        var total = files.reduce(0) { partial, file in
            let (sum, overflow) = partial.addingReportingOverflow(file.size)
            return overflow ? Int.max : sum
        }
        if total > limit {
            files.sort { $0.used == $1.used ? $0.url.path < $1.url.path : $0.used < $1.used }
        }
        for file in files where total > limit {
            try manager.removeItem(at: file.url)
            total -= file.size
        }
        return total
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
