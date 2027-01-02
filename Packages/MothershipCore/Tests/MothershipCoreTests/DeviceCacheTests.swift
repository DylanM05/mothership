import Foundation
import Testing
@testable import MothershipCore

struct DeviceCacheTests {
    private let root = FileManager.default.temporaryDirectory.appending(path: UUID().uuidString)
    private let a = UUID(), b = UUID()

    @Test func connectionIsolationAndDamagedData() async throws {
        defer { try? FileManager.default.removeItem(at: root) }
        let cache = DeviceCache(root: root)
        try await cache.store(["a"], as: "series", connection: a)
        try await cache.store(["b"], as: "series", connection: b)
        try await cache.removeAll(connection: a)
        try await cache.removeAll(connection: a)
        #expect(await cache.load([String].self, name: "series", connection: a) == nil)
        #expect(await cache.load([String].self, name: "series", connection: b) == ["b"])
        try await cache.storeData(Data("{broken".utf8), name: "series", connection: b)
        #expect(await cache.load([String].self, name: "series", connection: b) == nil)
    }

    @Test func retiredConnectionCannotBeRepopulated() async throws {
        defer { try? FileManager.default.removeItem(at: root) }
        let cache = DeviceCache(root: root)
        try await cache.storeData(Data([1]), name: "item", connection: a)
        try await cache.retire(a)
        #expect(await cache.data("item", connection: a) == nil)
        await #expect(throws: ServiceError.cancelled) {
            try await cache.storeData(Data([2]), name: "item", connection: a)
        }
        try await cache.storeData(Data([3]), name: "item", connection: b)
        #expect(await cache.data("item", connection: b) == Data([3]))
    }

    @Test func cancelledWriteDoesNotCreateFile() async throws {
        defer { try? FileManager.default.removeItem(at: root) }
        let cache = DeviceCache(root: root)
        let task = Task {
            withUnsafeCurrentTask { $0?.cancel() }
            try await cache.storeData(Data([1]), name: "item", connection: a)
        }
        await #expect(throws: ServiceError.cancelled) { try await task.value }
        #expect(await cache.data("item", connection: a) == nil)
    }

    @Test func rejectsUnsafeNamesAndSymlinks() async throws {
        defer { try? FileManager.default.removeItem(at: root) }
        let cache = DeviceCache(root: root)
        for name in ["", ".", "..", "../outside", "sub/file", "sub\\file", "bad\0name"] {
            await #expect(throws: DeviceCache.CacheError.invalidName) {
                try await cache.storeData(Data([1]), name: name, connection: a)
            }
            #expect(await cache.data(name, connection: a) == nil)
        }
        try FileManager.default.createDirectory(at: root, withIntermediateDirectories: true)
        let outside = root.appending(path: "outside")
        try FileManager.default.createDirectory(at: outside, withIntermediateDirectories: true)
        try FileManager.default.createSymbolicLink(at: root.appending(path: a.uuidString), withDestinationURL: outside)
        await #expect(throws: DeviceCache.CacheError.unavailable) {
            try await cache.storeData(Data([1]), name: "item", connection: a)
        }
        #expect(!FileManager.default.fileExists(atPath: outside.appending(path: "item").path))
    }

    @Test func trimUsesAccessTimeAndPeriodicWrites() async throws {
        defer { try? FileManager.default.removeItem(at: root) }
        let cache = DeviceCache(root: root, limit: 200)
        let blob = Data(repeating: 1, count: 100)
        for name in ["one", "two", "three"] {
            try await cache.storeData(blob, name: name, connection: a)
        }
        let folder = root.appending(path: a.uuidString)
        for (index, name) in ["one", "two", "three"].enumerated() {
            try FileManager.default.setAttributes([.modificationDate: Date(timeIntervalSince1970: Double(index + 1))], ofItemAtPath: folder.appending(path: name).path)
        }
        #expect(await cache.data("one", connection: a) == blob)
        let unrelated = root.appending(path: "unrelated")
        try Data([7]).write(to: unrelated)
        await cache.trim()
        #expect(try Data(contentsOf: unrelated) == Data([7]))
        #expect(await cache.data("two", connection: a) == nil)
        #expect(await cache.data("one", connection: a) == blob)
        #expect(await cache.data("three", connection: a) == blob)

        let periodic = DeviceCache(root: root.appending(path: "periodic"), limit: 0)
        for _ in 0..<100 { try await periodic.storeData(blob, name: "item", connection: b) }
        #expect(await periodic.data("item", connection: b) == nil)
    }
}
