import Foundation
import Testing
@testable import MothershipCore

private actor ControlledTransport: ServiceTransport {
    private(set) var sends = 0
    private(set) var sawPermit = false
    let hook: @Sendable () throws -> Void

    init(hook: @escaping @Sendable () throws -> Void = {}) { self.hook = hook }

    func send(_ request: ServiceRequest) async throws -> ServiceResponse {
        sends += 1
        sawPermit = RoutePermit.active != nil
        try hook()
        return ServiceResponse(status: 200, data: Data())
    }
}

struct RoutePermitTests {
    @Test func stalePermitCannotSendAndRevocationIsPermanent() async throws {
        let epoch = RouteEpoch()
        let base = ControlledTransport()
        let old = GuardedTransport(base: base, permit: .init(epoch: epoch, generation: try #require(epoch.current)))
        epoch.invalidate()
        await #expect(throws: ServiceError.cancelled) { try await old.send(.init(path: "/")) }
        #expect(await base.sends == 0)
        epoch.invalidate(permanent: true)
        epoch.invalidate()
        #expect(epoch.current == nil)
    }

    @Test func invalidationDuringSendDiscardsResponse() async throws {
        let epoch = RouteEpoch()
        let base = ControlledTransport { epoch.invalidate() }
        let transport = GuardedTransport(base: base, permit: .init(epoch: epoch, generation: try #require(epoch.current)))
        await #expect(throws: ServiceError.cancelled) { try await transport.send(.init(path: "/")) }
    }

    @Test(arguments: [false, true])
    func thrownFailureChecksPermitAndRestoresTaskLocal(invalidate: Bool) async throws {
        let epoch = RouteEpoch()
        let outerEpoch = RouteEpoch()
        let outer = RoutePermit(epoch: outerEpoch, generation: try #require(outerEpoch.current))
        let permit = RoutePermit(epoch: epoch, generation: try #require(epoch.current))
        let base = ControlledTransport {
            #expect(RoutePermit.active?.generation == permit.generation)
            if invalidate { epoch.invalidate() }
            throw ServiceError.unreachable
        }
        let transport = GuardedTransport(base: base, permit: permit)
        await RoutePermit.$active.withValue(outer) {
            await #expect(throws: invalidate ? ServiceError.cancelled : .unreachable) {
                try await transport.send(.init(path: "/"))
            }
            #expect(RoutePermit.active?.generation == outer.generation)
        }
        #expect(await base.sawPermit)
        #expect(RoutePermit.active == nil)
    }

    @Test func freshPermitSucceedsAndScopesNestedSend() async throws {
        let epoch = RouteEpoch()
        epoch.invalidate()
        let base = ControlledTransport()
        let transport = GuardedTransport(base: base, permit: .init(epoch: epoch, generation: try #require(epoch.current)))
        #expect(RoutePermit.active == nil)
        #expect(try await transport.send(.init(path: "/")).status == 200)
        #expect(await base.sawPermit)
        #expect(RoutePermit.active == nil)
    }

    @Test func cancellationDuringSendDiscardsResponse() async throws {
        let epoch = RouteEpoch()
        let base = ControlledTransport { withUnsafeCurrentTask { $0?.cancel() } }
        let transport = GuardedTransport(base: base, permit: .init(epoch: epoch, generation: try #require(epoch.current)))
        let task = Task { try await transport.send(.init(path: "/")) }
        await #expect(throws: ServiceError.cancelled) { try await task.value }
    }
}
