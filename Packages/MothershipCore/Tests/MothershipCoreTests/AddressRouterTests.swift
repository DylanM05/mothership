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
        await #expect(throws: ServiceError.cancelled) { try await old.transport.send(.init(path: "/data")) }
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
        let retained = try await subject.resolve()
        #expect(retained.slot == .local)
        tunnel.disconnect()
        #expect(await subject.inUse == nil)
        await #expect(throws: ServiceError.tailscaleOff) { try await retained.transport.send(.init(path: "/data")) }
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

private actor GatedRouterTransport: ServiceTransport {
    private(set) var starts = 0
    private(set) var cancellations = 0
    private var started: [CheckedContinuation<Void, Never>] = []
    func waitForStart() async {
        if starts > 0 { return }
        await withCheckedContinuation { started.append($0) }
    }
    func send(_ request: ServiceRequest) async throws -> ServiceResponse {
        starts += 1
        let current = starts
        let waiting = started
        started.removeAll()
        for continuation in waiting { continuation.resume() }
        if current == 1 {
            do { try await Task.sleep(for: .seconds(60)) }
            catch { cancellations += 1; throw error }
        }
        return .init(status: 200, data: Data("ok".utf8))
    }
}

extension AddressRouterTests {
    @Test func cancellingLastWaiterCancelsProbe() async throws {
        let gate = GatedRouterTransport()
        let connection = ServiceConnection(kind: .sonarr, name: "Test", local: .init(url: URL(string: "https://home")!))
        let subject = AddressRouter(connection: connection, probe: IdentityProbe(path: "/") { _ in true }) { _ in gate }
        let task = Task { try await subject.resolve() }
        await gate.waitForStart()
        task.cancel()
        await #expect(throws: CancellationError.self) { try await task.value }
        #expect(try await subject.resolve().slot == .local)
        #expect(await gate.starts == 2)
    }

    @Test func invalidationWakesWaiterAndStartsFreshProbe() async throws {
        let gate = GatedRouterTransport()
        let connection = ServiceConnection(kind: .sonarr, name: "Test", local: .init(url: URL(string: "https://home")!))
        let subject = AddressRouter(connection: connection, probe: IdentityProbe(path: "/") { _ in true }) { _ in gate }
        let task = Task { try await subject.resolve() }
        await gate.waitForStart()
        subject.invalidateNetwork()
        #expect(try await task.value.slot == .local)
        #expect(await gate.starts == 2)
    }
}


private actor DataFailureTransport: ServiceTransport {
    private(set) var requests: [ServiceRequest] = []
    func send(_ request: ServiceRequest) async throws -> ServiceResponse {
        requests.append(request)
        if request.path != "/identity" { throw ServiceError.unreachable }
        return .init(status: 200, data: Data("ok".utf8))
    }
}

extension AddressRouterTests {
    @Test func unreachableReadUsesAndRemembersAlternate() async throws {
        let local = DataFailureTransport(), second = RouterStub()
        let home = ServiceAddress(url: URL(string: "https://home")!)
        let connection = ServiceConnection(kind: .sonarr, name: "Test", local: home,
                                           second: .init(url: URL(string: "https://away")!))
        let subject = AddressRouter(connection: connection,
                                    probe: IdentityProbe(path: "/identity") { $0.data == Data("ok".utf8) }) {
            if $0 == home { return local }
            return second
        }
        let transport = RoutedTransport(router: subject)
        _ = try await transport.send(.init(path: "/data"))
        #expect(await subject.inUse == .second)
        _ = try await transport.send(.init(path: "/data"))
        #expect(await local.requests.count == 2)
        #expect(await second.requests.map(\.path) == ["/identity", "/data", "/data"])
    }

    @Test func unsafeAndLongRequestsAreNotReplayed() async throws {
        for request in [ServiceRequest(method: "POST", path: "/data"),
                        ServiceRequest(path: "/data", isAction: true),
                        ServiceRequest(path: "/data", timeout: 16)] {
            let local = DataFailureTransport(), second = RouterStub()
            let home = ServiceAddress(url: URL(string: "https://home")!)
            let connection = ServiceConnection(kind: .sonarr, name: "Test", local: home,
                                               second: .init(url: URL(string: "https://away")!))
            let subject = AddressRouter(connection: connection,
                                        probe: IdentityProbe(path: "/identity") { $0.data == Data("ok".utf8) }) {
                if $0 == home { return local }
                return second
            }
            await #expect(throws: ServiceError.unreachable) { try await RoutedTransport(router: subject).send(request) }
            #expect(await local.requests.count == 2)
            #expect(await second.requests.isEmpty)
            #expect(await subject.inUse == nil)
        }
    }
}

private actor GatedDataFailure: ServiceTransport {
    private var started: CheckedContinuation<Void, Never>?
    private var release: CheckedContinuation<Void, Never>?
    private var isStarted = false
    func waitForData() async {
        if isStarted { return }
        await withCheckedContinuation { started = $0 }
    }
    func fail() { release?.resume(); release = nil }
    func send(_ request: ServiceRequest) async throws -> ServiceResponse {
        if request.path == "/identity" { return .init(status: 200, data: Data("ok".utf8)) }
        isStarted = true
        started?.resume()
        started = nil
        await withCheckedContinuation { release = $0 }
        throw ServiceError.unreachable
    }
}

extension AddressRouterTests {
    @Test func invalidationDuringFailureDoesNotReplay() async throws {
        let local = GatedDataFailure(), second = RouterStub()
        let home = ServiceAddress(url: URL(string: "https://home")!)
        let connection = ServiceConnection(kind: .sonarr, name: "Test", local: home,
                                           second: .init(url: URL(string: "https://away")!))
        let subject = AddressRouter(connection: connection,
                                    probe: IdentityProbe(path: "/identity") { $0.data == Data("ok".utf8) }) {
            if $0 == home { return local }
            return second
        }
        let task = Task { try await RoutedTransport(router: subject).send(.init(path: "/data")) }
        await local.waitForData()
        subject.invalidateNetwork()
        await local.fail()
        await #expect(throws: ServiceError.cancelled) { try await task.value }
        #expect(await second.requests.isEmpty)
    }
}

private actor GatedAlternate: ServiceTransport {
    private(set) var probes = 0
    private var started: CheckedContinuation<Void, Never>?
    private var release: CheckedContinuation<Void, Never>?
    func waitForProbe() async {
        if probes > 0 { return }
        await withCheckedContinuation { started = $0 }
    }
    func open() { release?.resume(); release = nil }
    func send(_ request: ServiceRequest) async throws -> ServiceResponse {
        if request.path == "/identity" {
            probes += 1
            guard probes == 1 else { throw ServiceError.unreachable }
            started?.resume()
            started = nil
            await withCheckedContinuation { release = $0 }
        }
        return .init(status: 200, data: Data("ok".utf8))
    }
}

extension AddressRouterTests {
    @Test func recoverySharesAlternateWithConcurrentResolution() async throws {
        let local = DataFailureTransport(), second = GatedAlternate()
        let home = ServiceAddress(url: URL(string: "https://home")!)
        let connection = ServiceConnection(kind: .sonarr, name: "Test", local: home,
                                           second: .init(url: URL(string: "https://away")!))
        let subject = AddressRouter(connection: connection,
                                    probe: IdentityProbe(path: "/identity") { $0.data == Data("ok".utf8) }) {
            if $0 == home { return local }
            return second
        }
        _ = try await subject.resolve()
        let transport = RoutedTransport(router: subject)
        try await withThrowingTaskGroup(of: Void.self) { group in
            for _ in 0..<8 { group.addTask { _ = try await transport.send(.init(path: "/data")) } }
            await second.waitForProbe()
            group.addTask {
                let slot = try await subject.resolve().slot
                #expect(slot == .second)
            }
            await second.open()
            try await group.waitForAll()
        }
        #expect(await second.probes == 1)
        #expect(await subject.inUse == .second)
        #expect(try await subject.resolve().slot == .second)
    }
}

extension AddressRouterTests {
    @Test func delayedFailureDoesNotDisplaceNewerSelection() async throws {
        let local = GatedDataFailure(), second = RouterStub()
        let home = ServiceAddress(url: URL(string: "https://home")!)
        let connection = ServiceConnection(kind: .sonarr, name: "Test", local: home,
                                           second: .init(url: URL(string: "https://away")!))
        let subject = AddressRouter(connection: connection,
                                    probe: IdentityProbe(path: "/identity") { $0.data == Data("ok".utf8) }) {
            if $0 == home { return local }
            return second
        }
        let old = try await subject.resolve()
        let task = Task { try await RoutedTransport(router: subject).send(.init(path: "/data")) }
        await local.waitForData()
        await subject.drop(old)
        let newer = try await subject.resolve()
        #expect(newer.slot == .local)
        await local.fail()
        await #expect(throws: ServiceError.unreachable) { try await task.value }
        #expect(await subject.inUse == .local)
        #expect(await second.requests.isEmpty)
    }
}

private actor ProbeExchangeCounter {
    private(set) var requests: [URLRequest] = []
    func record(_ request: URLRequest) { requests.append(request) }
}

private func httpProbeRouter(local localExchange: @escaping HTTPProbeTransport.Exchange,
                             second secondExchange: (@Sendable (URLRequest, HTTPTaskGuard) async throws -> (Data, URLResponse))? = nil,
                             probePath: String = "/identity",
                             matches: @escaping @Sendable (ServiceResponse) -> Bool = { $0.data == Data("ok".utf8) }) -> AddressRouter {
    let home = ServiceAddress(url: URL(string: "https://home.invalid")!)
    let away = secondExchange.map { _ in ServiceAddress(url: URL(string: "https://away.invalid")!) }
    let connection = ServiceConnection(kind: .sonarr, name: "Test", local: home, second: away)
    return AddressRouter(connection: connection, probe: IdentityProbe(path: probePath, matches: matches),
                         tailscaleConnected: { true }, headStart: .seconds(1)) { address in
        HTTPProbeTransport(address: address, tailscaleConnected: { true },
                           exchange: address == home ? localExchange : (secondExchange ?? localExchange))
    }
}

extension AddressRouterTests {
    @Test func aStrangersErrorPageIsNotTheService() async {
        for status in [401, 403, 404, 500] {
            let localCalls = ProbeExchangeCounter(), secondCalls = ProbeExchangeCounter()
            let subject = httpProbeRouter(local: { request, _ in
                await localCalls.record(request)
                return (Data("stranger".utf8),
                        HTTPURLResponse(url: request.url!, statusCode: status, httpVersion: nil, headerFields: nil)!)
            }, second: { request, _ in
                await secondCalls.record(request)
                throw URLError(.timedOut)
            })
            await #expect(throws: AddressRouterError.identityMismatch) { try await subject.resolve() }
            for calls in [localCalls, secondCalls] {
                let recorded = await calls.requests
                #expect(recorded.count == 1)
                let request = recorded.first
                #expect(request?.httpMethod == "GET")
                #expect(request?.httpBody == nil)
                #expect(request?.value(forHTTPHeaderField: "Authorization") == nil)
            }
        }
    }

    @Test func unexpectedResponseAndOversizedBodyAreIdentityMismatch() async {
        let nonHTTP = httpProbeRouter(local: { request, _ in
            (Data(), URLResponse(url: request.url!, mimeType: nil, expectedContentLength: 0, textEncodingName: nil))
        })
        await #expect(throws: AddressRouterError.identityMismatch) { try await nonHTTP.resolve() }

        let oversized = httpProbeRouter(local: { request, _ in
            (Data(count: HTTPProbeTransport.bodyLimit + 1),
             HTTPURLResponse(url: request.url!, statusCode: 200, httpVersion: nil, headerFields: nil)!)
        })
        await #expect(throws: AddressRouterError.identityMismatch) { try await oversized.resolve() }

        let invalid = httpProbeRouter(local: { _, _ in
            Issue.record("Unexpected exchange")
            throw CancellationError()
        }, probePath: "invalid://")
        await #expect(throws: ServiceError.unreachable) { try await invalid.resolve() }
    }

    @Test func certificateErrorsOutrankIdentityMismatch() async {
        let subject = httpProbeRouter(local: { request, _ in
            (Data("stranger".utf8),
             HTTPURLResponse(url: request.url!, statusCode: 403, httpVersion: nil, headerFields: nil)!)
        }, second: { _, _ in
            throw ServiceError.certificateUntrusted(fingerprint: "abc")
        })
        await #expect(throws: ServiceError.certificateUntrusted(fingerprint: "abc")) { try await subject.resolve() }

        let changed = httpProbeRouter(local: { request, _ in
            (Data("stranger".utf8),
             HTTPURLResponse(url: request.url!, statusCode: 500, httpVersion: nil, headerFields: nil)!)
        }, second: { _, _ in
            throw ServiceError.certificateChanged(old: "old", new: "new")
        })
        await #expect(throws: ServiceError.certificateChanged(old: "old", new: "new")) { try await changed.resolve() }
    }
}
