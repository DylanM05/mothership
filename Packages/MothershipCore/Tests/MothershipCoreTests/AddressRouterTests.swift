import Foundation
import Testing
@testable import MothershipCore

private actor RouterStub: ServiceTransport {
    private(set) var requests: [ServiceRequest] = []
    let result: Result<ServiceResponse, ServiceError>
    let delay: Duration
    init(_ result: Result<ServiceResponse, ServiceError> = .success(.init(status: 200, data: Data("ok".utf8))),
         delay: Duration = .zero) {
        self.result = result
        self.delay = delay
    }
    func send(_ request: ServiceRequest) async throws -> ServiceResponse {
        requests.append(request)
        if delay != .zero { try await Task.sleep(for: delay) }
        return try result.get()
    }
}

private final class RouterClock: @unchecked Sendable {
    private let lock = NSLock()
    private var instant = ContinuousClock.now
    var now: ContinuousClock.Instant { lock.withLock { instant } }
    func advance(_ duration: Duration) { lock.withLock { instant += duration } }
}

private func router(_ local: RouterStub, _ second: RouterStub,
                    localURL: String = "https://home", secondURL: String = "https://away",
                    clock: RouterClock = RouterClock(), headStart: Duration = .seconds(1)) -> AddressRouter {
    let home = ServiceAddress(url: URL(string: localURL)!)
    let connection = ServiceConnection(kind: .sonarr, name: "Test", local: home,
                                       second: ServiceAddress(url: URL(string: secondURL)!))
    return AddressRouter(connection: connection,
                         probe: IdentityProbe(path: "/identity") { $0.data == Data("ok".utf8) },
                         now: { clock.now }, tailscaleConnected: { true }, headStart: headStart) {
        $0 == home ? local : second
    }
}

struct AddressRouterTests {
    @Test func preferredRouteUsesCredentialFreeGetAndIsRemembered() async throws {
        let local = RouterStub(), second = RouterStub()
        let subject = router(local, second)
        #expect(try await subject.resolve().slot == .local)
        #expect(try await subject.resolve().slot == .local)
        let requests = await local.requests
        #expect(requests.count == 1)
        let request = try #require(requests.first)
        #expect(request.method == "GET" && !request.sendsKey && request.body == nil)
        #expect(await second.requests.isEmpty)
    }

    @Test func mismatchFallsBackAndEncryptedAddressIsPreferred() async throws {
        let stranger = RouterStub(.success(.init(status: 200, data: Data("other".utf8))))
        #expect(try await router(stranger, RouterStub()).resolve().slot == .second)
        let local = RouterStub()
        #expect(try await router(local, RouterStub(), localURL: "http://192.168.1.10").resolve().slot == .second)
        #expect(await local.requests.isEmpty)
    }

    @Test func slowPreferredRouteStartsFallback() async throws {
        let slow = RouterStub(delay: .seconds(10))
        #expect(try await router(slow, RouterStub(), headStart: .milliseconds(10)).resolve().slot == .second)
        #expect(await slow.requests.count == 1)
    }

    @Test func unencryptedRouteExpiresAndNetworkChangeInvalidatesPermits() async throws {
        let clock = RouterClock(), local = RouterStub()
        let subject = router(local, RouterStub(.failure(.unreachable)), localURL: "http://192.168.1.10", clock: clock)
        let old = try await subject.resolve()
        clock.advance(.seconds(4))
        _ = try await subject.resolve()
        #expect(await local.requests.count == 1)
        clock.advance(.seconds(1))
        _ = try await subject.resolve()
        #expect(await local.requests.count == 2)
        subject.invalidateNetwork()
        await #expect(throws: ServiceError.cancelled) { try await old.transport.send(.init(path: "/data")) }
        _ = try await subject.resolve()
        #expect(await local.requests.count == 3)
        subject.revoke()
        await #expect(throws: ServiceError.cancelled) { try await subject.resolve() }
    }

    @Test func concurrentResolutionsShareProbe() async throws {
        let local = RouterStub(delay: .milliseconds(30))
        let subject = router(local, RouterStub(), headStart: .seconds(1))
        try await withThrowingTaskGroup(of: Void.self) { group in
            for _ in 0..<20 { group.addTask { _ = try await subject.resolve() } }
            try await group.waitForAll()
        }
        #expect(await local.requests.count == 1)
    }

    @Test func publicPlainAddressCannotBecomeCredentialRoute() async {
        let local = RouterStub(), second = RouterStub(.failure(.unreachable))
        let subject = router(local, second, localURL: "http://8.8.8.8")
        await #expect(throws: ServiceError.unencryptedPublic) { try await subject.resolve() }
        #expect(await local.requests.isEmpty)
    }
}

private final class TunnelFlag: @unchecked Sendable {
    private let lock = NSLock()
    private var value = true
    var connected: Bool { lock.withLock { value } }
    func disconnect() { lock.withLock { value = false } }
}

private struct UnexpectedFailure: Error {}
private struct UnknownErrorTransport: ServiceTransport {
    func send(_ request: ServiceRequest) async throws -> ServiceResponse { throw UnexpectedFailure() }
}

extension AddressRouterTests {
    @Test func cachedTunnelRouteIsRecheckedAfterTunnelLoss() async throws {
        let tunnel = TunnelFlag(), local = RouterStub(), second = RouterStub(.failure(.unreachable))
        let home = ServiceAddress(url: URL(string: "http://100.64.0.1")!)
        let connection = ServiceConnection(kind: .sonarr, name: "Test", local: home,
                                           second: ServiceAddress(url: URL(string: "http://192.168.1.1")!))
        let subject = AddressRouter(connection: connection,
                                    probe: IdentityProbe(path: "/identity") { $0.data == Data("ok".utf8) },
                                    tailscaleConnected: { tunnel.connected }, headStart: .seconds(1)) {
            $0 == home ? local : second
        }
        #expect(try await subject.resolve().slot == .local)
        tunnel.disconnect()
        await #expect(throws: ServiceError.tailscaleOff) { try await subject.resolve() }
        #expect(await local.requests.count == 1)
    }

    @Test func unknownProbeErrorIsSanitized() async {
        let connection = ServiceConnection(kind: .sonarr, name: "Test",
                                           local: ServiceAddress(url: URL(string: "https://home")!))
        let subject = AddressRouter(connection: connection, probe: IdentityProbe(path: "/identity") { _ in true }) { _ in
            UnknownErrorTransport()
        }
        await #expect(throws: ServiceError.unreachable) { try await subject.resolve() }
    }
}
