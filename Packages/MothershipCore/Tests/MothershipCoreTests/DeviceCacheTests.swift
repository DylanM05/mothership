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

    @Test func restartedCacheCountsExistingFilesAndEvictsLeastRecentlyUsed() async throws {
        defer { try? FileManager.default.removeItem(at: root) }
        let blob = Data(repeating: 1, count: 100)
        let first = DeviceCache(root: root, limit: 200)
        try await first.storeData(blob, name: "one", connection: a)
        try await first.storeData(blob, name: "two", connection: a)
        let folder = root.appending(path: a.uuidString)
        try FileManager.default.setAttributes([.modificationDate: Date(timeIntervalSince1970: 1)], ofItemAtPath: folder.appending(path: DeviceCache.filename("one")).path)
        try FileManager.default.setAttributes([.modificationDate: Date(timeIntervalSince1970: 2)], ofItemAtPath: folder.appending(path: DeviceCache.filename("two")).path)
        let unrelated = root.appending(path: "unrelated")
        try Data([7]).write(to: unrelated)

        let restarted = DeviceCache(root: root, limit: 200)
        try await restarted.storeData(blob, name: "three", connection: b)
        #expect(await restarted.data("one", connection: a) == nil)
        #expect(await restarted.data("two", connection: a) == blob)
        #expect(await restarted.data("three", connection: b) == blob)
        #expect(try Data(contentsOf: unrelated) == Data([7]))
    }

    @Test func oversizedReplacementPreservesExistingData() async throws {
        defer { try? FileManager.default.removeItem(at: root) }
        let cache = DeviceCache(root: root, limit: 2)
        try await cache.storeData(Data([1, 2]), name: "item", connection: a)
        await #expect(throws: DeviceCache.CacheError.unavailable) {
            try await cache.storeData(Data([3, 4, 5]), name: "item", connection: a)
        }
        #expect(await cache.data("item", connection: a) == Data([1, 2]))
    }
    @Test func corruptTypedLoadDoesNotRefreshRecency() async throws {
        defer { try? FileManager.default.removeItem(at: root) }
        let cache = DeviceCache(root: root, limit: 2)
        try await cache.storeData(Data("x".utf8), name: "bad", connection: a)
        try await cache.storeData(Data("1".utf8), name: "good", connection: a)
        let folder = root.appending(path: a.uuidString)
        try FileManager.default.setAttributes([.modificationDate: Date(timeIntervalSince1970: 1)], ofItemAtPath: folder.appending(path: DeviceCache.filename("bad")).path)
        try FileManager.default.setAttributes([.modificationDate: Date(timeIntervalSince1970: 2)], ofItemAtPath: folder.appending(path: DeviceCache.filename("good")).path)
        let restarted = DeviceCache(root: root, limit: 2)
        #expect(await restarted.load(Int.self, name: "bad", connection: a) == nil)
        try await restarted.storeData(Data("2".utf8), name: "new", connection: a)
        #expect(await restarted.data("bad", connection: a) == nil)
        #expect(await restarted.load(Int.self, name: "good", connection: a) == 1)
    }

    @Test func replacementCountsExistingTargetBeforeEviction() async throws {
        defer { try? FileManager.default.removeItem(at: root) }
        let first = DeviceCache(root: root, limit: 4)
        try await first.storeData(Data([1, 2]), name: "older", connection: a)
        try await first.storeData(Data([3, 4]), name: "newer", connection: a)
        let folder = root.appending(path: a.uuidString)
        try FileManager.default.setAttributes([.modificationDate: Date(timeIntervalSince1970: 1)], ofItemAtPath: folder.appending(path: DeviceCache.filename("older")).path)
        try FileManager.default.setAttributes([.modificationDate: Date(timeIntervalSince1970: 2)], ofItemAtPath: folder.appending(path: DeviceCache.filename("newer")).path)
        let restarted = DeviceCache(root: root, limit: 3)
        try await restarted.storeData(Data([5]), name: "newer", connection: a)
        #expect(await restarted.data("older", connection: a) == Data([1, 2]))
        #expect(await restarted.data("newer", connection: a) == Data([5]))
    }

    @Test func purgedEvictionCandidateDoesNotBlockWrite() async throws {
        defer { try? FileManager.default.removeItem(at: root) }
        let cache = DeviceCache(root: root, limit: 2)
        try await cache.storeData(Data([1, 2]), name: "purged", connection: a)
        try FileManager.default.removeItem(at: root.appending(path: a.uuidString).appending(path: DeviceCache.filename("purged")))
        try await cache.storeData(Data([3, 4]), name: "new", connection: a)
        #expect(await cache.data("new", connection: a) == Data([3, 4]))
    }

    @Test func removeAllReleasesIndexedSpace() async throws {
        defer { try? FileManager.default.removeItem(at: root) }
        let first = DeviceCache(root: root, limit: 4)
        try await first.storeData(Data([1, 2]), name: "removed", connection: a)
        try await first.storeData(Data([3, 4]), name: "kept", connection: b)
        let restarted = DeviceCache(root: root, limit: 4)
        try await restarted.storeData(Data(), name: "index", connection: b)
        try await restarted.removeAll(connection: a)
        try await restarted.storeData(Data([5, 6]), name: "new", connection: b)
        #expect(await restarted.data("kept", connection: b) == Data([3, 4]))
        #expect(await restarted.data("new", connection: b) == Data([5, 6]))
    }

    @Test func caseDistinctNamesRemainIndependent() async throws {
        defer { try? FileManager.default.removeItem(at: root) }
        let cache = DeviceCache(root: root, limit: 2)
        try await cache.storeData(Data([1]), name: "item", connection: a)
        try await cache.storeData(Data([2]), name: "ITEM", connection: a)
        #expect(await cache.data("item", connection: a) == Data([1]))
        #expect(await cache.data("ITEM", connection: a) == Data([2]))
    }

    @Test func purgedNewerEntryIsReconciledBeforeEviction() async throws {
        defer { try? FileManager.default.removeItem(at: root) }
        let cache = DeviceCache(root: root, limit: 2)
        try await cache.storeData(Data([1]), name: "old", connection: a)
        try await cache.storeData(Data([2]), name: "new", connection: a)
        try FileManager.default.removeItem(at: root.appending(path: a.uuidString).appending(path: DeviceCache.filename("new")))
        try await cache.storeData(Data([3]), name: "third", connection: a)
        #expect(await cache.data("old", connection: a) == Data([1]))
    }

    @Test func failedAtomicWritePreservesExistingFiles() async throws {
        defer { try? FileManager.default.removeItem(at: root) }
        let first = DeviceCache(root: root, limit: 1)
        try await first.storeData(Data([1]), name: "old", connection: a)
        let failing = DeviceCache(root: root, limit: 1)
        let target = root.appending(path: a.uuidString).appending(path: DeviceCache.filename("new"))
        try FileManager.default.createDirectory(at: target, withIntermediateDirectories: false)
        await #expect(throws: DeviceCache.CacheError.unavailable) {
            try await failing.storeData(Data([2]), name: "new", connection: a)
        }
        #expect(await failing.data("old", connection: a) == Data([1]))
    }

    @Test func purgeBeforeUnpressuredWriteIsReconciled() async throws {
        defer { try? FileManager.default.removeItem(at: root) }
        let cache = DeviceCache(root: root, limit: 3)
        try await cache.storeData(Data([1]), name: "a", connection: a)
        try await cache.storeData(Data([2]), name: "b", connection: a)
        try FileManager.default.removeItem(at: root.appending(path: a.uuidString).appending(path: DeviceCache.filename("b")))
        try await cache.storeData(Data([3]), name: "c", connection: a)
        try await cache.storeData(Data([4]), name: "d", connection: a)
        #expect(await cache.data("a", connection: a) == Data([1]))
    }

    @Test func noncanonicalUnrelatedDirectoryIsIgnored() async throws {
        defer { try? FileManager.default.removeItem(at: root) }
        let lower = root.appending(path: a.uuidString.lowercased())
        try FileManager.default.createDirectory(at: lower, withIntermediateDirectories: true)
        let old = lower.appending(path: DeviceCache.filename("old"))
        try Data([9]).write(to: old)
        let aliases = FileManager.default.fileExists(atPath: root.appending(path: a.uuidString).path)
        let cache = DeviceCache(root: root, limit: 1)
        try await cache.storeData(Data([1]), name: "new", connection: a)
        #expect(await cache.data("new", connection: a) == Data([1]))
        if aliases {
            #expect(!FileManager.default.fileExists(atPath: old.path))
        } else {
            #expect(try Data(contentsOf: old) == Data([9]))
        }
    }

}
