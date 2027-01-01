import Testing
@testable import MothershipCore

@Suite struct SessionLoginTests {
    private actor Counter {
        var calls = 0
        func next() -> Int {
            calls += 1
            return calls
        }
    }

    @Test func coalescesConcurrentCallsAndCachesResult() async throws {
        let session = SessionLogin<Int>()
        let counter = Counter()
        try await withThrowingTaskGroup(of: Int.self) { group in
            for _ in 0..<16 {
                group.addTask {
                    try await session.value { await counter.next() }
                }
            }
            for try await value in group { #expect(value == 1) }
        }
        #expect(try await session.value { 2 } == 1)
        #expect(await counter.calls == 1)
    }

    @Test func staleExpiryDoesNotClearNewValue() async throws {
        let session = SessionLogin<Int>()
        _ = try await session.value { 1 }
        await session.expire(1)
        #expect(try await session.value { 2 } == 2)
        await session.expire(1)
        #expect(try await session.value { 3 } == 2)
    }

    @Test func failureIsRetried() async throws {
        let session = SessionLogin<Int>()
        enum Failure: Error { case login }
        await #expect(throws: Failure.self) {
            try await session.value { throw Failure.login }
        }
        #expect(try await session.value { 3 } == 3)
        #expect(try await session.value { 4 } == 3)
    }

    @Test func sessionsAreIndependent() async throws {
        let first = SessionLogin<Int>()
        let second = SessionLogin<Int>()
        #expect(try await first.value { 1 } == 1)
        #expect(try await second.value { 2 } == 2)
        await first.expire(1)
        #expect(try await first.value { 3 } == 3)
        #expect(try await second.value { 4 } == 2)
    }
}
