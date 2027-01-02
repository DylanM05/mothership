import Foundation
import CryptoKit
import Darwin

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
    private let stage: @Sendable (Data, URL) throws -> Void
    private struct Entry { var size: Int; var used: Date }
    private var entries: [URL: Entry]?
    private var usage = 0
    private var retired: Set<UUID> = []

    public init(root: URL, limit: Int = 300 << 20) {
        self.root = root
        self.limit = max(0, limit)
        self.stage = { try $0.write(to: $1, options: Self.writing) }
    }

    init(root: URL, limit: Int, stage: @escaping @Sendable (Data, URL) throws -> Void) {
        self.root = root
        self.limit = max(0, limit)
        self.stage = stage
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
            if entries == nil { try scan() }
            let staged = root.appending(path: ".staged-\(UUID().uuidString)")
            defer { try? FileManager.default.removeItem(at: staged) }
            try stage(data, staged)
            let target = file(name, connection)
            let oldSize = entries?[target]?.size ?? 0
            if usage - oldSize > limit - data.count, let current = entries {
                for (url, entry) in current where !FileManager.default.fileExists(atPath: url.path) {
                    usage -= entry.size
                    entries?.removeValue(forKey: url)
                }
            }
            let replacementSize = entries?[target]?.size ?? 0
            let older: ((key: URL, value: Entry), (key: URL, value: Entry)) -> Bool = {
                $0.value.used == $1.value.used ? $0.key.path < $1.key.path : $0.value.used < $1.value.used
            }
            var remaining: [(key: URL, value: Entry)]?
            while usage - replacementSize > limit - data.count {
                let victim: (key: URL, value: Entry)?
                if remaining != nil {
                    victim = remaining?.popLast()
                } else {
                    victim = entries?.lazy.filter { $0.key != target }.min(by: older)
                }
                guard let victim, !isSymbolicLink(victim.key.deletingLastPathComponent()), !isSymbolicLink(victim.key) else {
                    throw CacheError.unavailable
                }
                do { try FileManager.default.removeItem(at: victim.key) }
                catch {
                    let error = error as NSError
                    guard error.domain == NSCocoaErrorDomain && error.code == NSFileNoSuchFileError else { throw error }
                }
                usage -= victim.value.size
                entries?.removeValue(forKey: victim.key)
                if remaining == nil && usage - replacementSize > limit - data.count {
                    remaining = entries?.filter { $0.key != target }.sorted { older($1, $0) }
                }
            }
            guard rename(staged.path, target.path) == 0 else { throw CacheError.unavailable }
            usage = usage - replacementSize + data.count
            entries?[target] = Entry(size: data.count, used: Date())
        } catch {
            entries = nil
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
                entries = nil
                throw CacheError.unavailable
            }
        }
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
        for directory in directories where UUID(uuidString: directory.lastPathComponent) != nil && !isSymbolicLink(directory) {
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
