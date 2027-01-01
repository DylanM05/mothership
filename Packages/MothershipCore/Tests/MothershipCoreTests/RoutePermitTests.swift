import Foundation
import Testing
@testable import MothershipCore

private actor ControlledTransport: ServiceTransport {
    private(set) var sends = 0
    private(set) var sawPermit = false
    let hook: @Sendable () -> Void

    init(hook: @escaping @Sendable () -> Void = {}) { self.hook = hook }

    func send(_ request: ServiceRequest) async throws -> ServiceResponse {
        sends += 1
        sawPermit = RoutePermit.active != nil
        hook()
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
