import Foundation
import CryptoKit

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
    private struct Entry { var size: Int; var used: Date }
    private var entries: [URL: Entry]?
    private var directories: [String: Date] = [:]
    private var usage = 0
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
        let url = file(name, connection), now = Date()
        do {
            try FileManager.default.setAttributes([.modificationDate: now], ofItemAtPath: url.path)
            if entries?[url] != nil { entries?[url]?.used = now }
        } catch { entries = nil }
    }

    public func storeData(_ data: Data, name: String, connection: UUID) throws {
        guard !retired.contains(connection), !Task.isCancelled else { throw ServiceError.cancelled }
        guard valid(name) else { throw CacheError.invalidName }
        guard data.count <= limit else { throw CacheError.unavailable }
        do {
            guard safeFolder(connection) else { throw CacheError.unavailable }
            try FileManager.default.createDirectory(at: folder(connection), withIntermediateDirectories: true)
            guard safeFolder(connection), !isSymbolicLink(file(name, connection)) else { throw CacheError.unavailable }
            if entries == nil { try? scan() }
            let directoryPath = folder(connection).standardizedFileURL.path
            if let previous = directories[directoryPath], directoryDate(directoryPath) != previous {
                do { try scan() } catch { entries = nil }
            }
            let target = file(name, connection)
            if usage - (entries?[target]?.size ?? 0) > limit - data.count {
                if directories.contains(where: { directoryDate($0.key) != $0.value }) {
                    do { try scan() } catch { entries = nil }
                }
            }
            try data.write(to: target, options: Self.writing)
            if entries != nil {
                usage = usage - (entries?[target]?.size ?? 0) + data.count
                entries?[target] = Entry(size: data.count, used: Date())
                refreshDirectory(folder(connection))
                do { try trim(excluding: target) } catch { entries = nil }
            }

        } catch {
            entries = nil
            throw CacheError.unavailable
        }
    }

    private func trim(excluding target: URL) throws {
        let older: ((key: URL, value: Entry), (key: URL, value: Entry)) -> Bool = {
            $0.value.used == $1.value.used ? $0.key.path < $1.key.path : $0.value.used < $1.value.used
        }
        var remaining: [(key: URL, value: Entry)]?
        var failed = false
        while usage > limit {
            let victim = remaining != nil ? remaining?.popLast() : entries?.lazy.filter { $0.key != target }.min(by: older)
            guard let victim else { throw CacheError.unavailable }
            do {
                guard !isSymbolicLink(victim.key.deletingLastPathComponent()), !isSymbolicLink(victim.key) else { throw CacheError.unavailable }
                try FileManager.default.removeItem(at: victim.key)
            } catch {
                let error = error as NSError
                if error.domain != NSCocoaErrorDomain || error.code != NSFileNoSuchFileError {
                    failed = true
                    if remaining == nil {
                        remaining = entries?.filter { $0.key != target && $0.key != victim.key }.sorted { older($1, $0) }
                    }
                    continue
                }
            }
            usage -= victim.value.size
            entries?.removeValue(forKey: victim.key)
            refreshDirectory(victim.key.deletingLastPathComponent())
            if remaining == nil && usage > limit {
                remaining = entries?.filter { $0.key != target }.sorted { older($1, $0) }
            }
        }
        if failed { entries = nil }
    }

    private func directoryDate(_ path: String) -> Date? {
        (try? FileManager.default.attributesOfItem(atPath: path)[.modificationDate]) as? Date
    }

    private func refreshDirectory(_ url: URL) {
        let path = url.standardizedFileURL.path
        directories[path] = directoryDate(path)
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
                entries = nil
                throw CacheError.unavailable
            }
        }
        directories.removeValue(forKey: folder(connection).standardizedFileURL.path)
        if let current = entries {
            for (url, entry) in current where url.deletingLastPathComponent().standardizedFileURL.path == folder(connection).standardizedFileURL.path {
                usage -= entry.size
                entries?.removeValue(forKey: url)
            }
        }
    }

    private func scan() throws {
        let manager = FileManager.default
        let keys: Set<URLResourceKey> = [.fileSizeKey, .contentModificationDateKey, .isRegularFileKey, .isSymbolicLinkKey]
        let directories: [URL]
        do {
            directories = try manager.contentsOfDirectory(at: root, includingPropertiesForKeys: nil)
        } catch {
            let error = error as NSError
            if error.domain == NSCocoaErrorDomain && (error.code == NSFileNoSuchFileError || error.code == NSFileReadNoSuchFileError) {
                entries = [:]; usage = 0
                return
            }
            throw error
        }
        var found: [URL: Entry] = [:]
        var total = 0
        for candidate in directories {
            guard let directory = ownedDirectory(candidate) else { continue }
            for file in try manager.contentsOfDirectory(at: directory, includingPropertiesForKeys: Array(keys)) {
                let values = try file.resourceValues(forKeys: keys)
                guard values.isRegularFile == true, values.isSymbolicLink != true else { continue }
                let size = values.fileSize ?? 0
                let (sum, overflow) = total.addingReportingOverflow(size)
                guard !overflow else { throw CacheError.unavailable }
                total = sum
                found[canonical(file)] = Entry(size: size, used: values.contentModificationDate ?? .distantPast)
            }
        }
        entries = found
        usage = total
        self.directories = [:]
        for candidate in directories {
            if let directory = ownedDirectory(candidate) { refreshDirectory(directory) }
        }
    }

    private func ownedDirectory(_ candidate: URL) -> URL? {
        guard let id = UUID(uuidString: candidate.lastPathComponent), !isSymbolicLink(candidate) else { return nil }
        let canonical = folder(id)
        guard !isSymbolicLink(canonical) else { return nil }
        if candidate.lastPathComponent == id.uuidString { return canonical }
        let manager = FileManager.default
        guard let a = try? manager.attributesOfItem(atPath: candidate.path),
              let b = try? manager.attributesOfItem(atPath: canonical.path),
              let inode = a[.systemFileNumber] as? NSNumber, inode == b[.systemFileNumber] as? NSNumber,
              let device = a[.systemNumber] as? NSNumber, device == b[.systemNumber] as? NSNumber else { return nil }
        return canonical
    }

    private func valid(_ name: String) -> Bool {
        !name.isEmpty && name != "." && name != ".." && !name.contains("/") && !name.contains("\\") && !name.contains("\0")
    }

    private func isSymbolicLink(_ url: URL) -> Bool {
        (try? FileManager.default.attributesOfItem(atPath: url.path)[.type] as? FileAttributeType) == .typeSymbolicLink
    }

    private func safeFolder(_ connection: UUID) -> Bool { !isSymbolicLink(folder(connection)) }
    private func folder(_ connection: UUID) -> URL { root.appending(path: connection.uuidString) }
    static func filename(_ name: String) -> String {
        SHA256.hash(data: Data(name.precomposedStringWithCanonicalMapping.utf8)).map { String(format: "%02x", $0) }.joined()
    }
    private func canonical(_ url: URL) -> URL { URL(fileURLWithPath: url.standardizedFileURL.path, isDirectory: false) }
    private func file(_ name: String, _ connection: UUID) -> URL { canonical(folder(connection).appending(path: Self.filename(name))) }
}
