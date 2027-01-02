import Foundation

public enum AddressSlot: String, Sendable, CaseIterable {
    case local, second
}

/// A credential-free GET and a service-specific check of its response.
public struct IdentityProbe: Sendable {
    public let path: String
    public let matches: @Sendable (ServiceResponse) -> Bool

    public init(path: String, matches: @escaping @Sendable (ServiceResponse) -> Bool) {
        self.path = path
        self.matches = matches
    }
}

public enum AddressRouterError: Error, Equatable, Sendable {
    case identityMismatch
}

public actor AddressRouter {
    /// Injected transports must enforce destination approval and cooperate with cancellation and request timeouts.
    /// Returned transports recheck route policy before each send.
    public struct Route: Sendable {
        public let slot: AddressSlot
        public let transport: any ServiceTransport
        fileprivate let id: UUID
        fileprivate let generation: UUID
    }

    private struct Candidate: Sendable {
        let slot: AddressSlot
        let address: ServiceAddress
        var unencrypted: Bool { AddressSafety.classify(address.url) == .homeNetwork }
    }

    private let candidates: [Candidate]
    private let probe: IdentityProbe
    private let makeTransport: @Sendable (ServiceAddress) -> any ServiceTransport
    private let now: @Sendable () -> ContinuousClock.Instant
    private let tailscaleConnected: @Sendable () -> Bool
    private let headStart: Duration
    private nonisolated let epoch = RouteEpoch()
    private struct Selection: Sendable {
        let route: Route
        let expires: ContinuousClock.Instant?
    }
    private var remembered: (route: Route, generation: UUID, expires: ContinuousClock.Instant?)?
    private var running: (id: UUID, generation: UUID, excluding: AddressSlot?, task: Task<Void, Never>)?
    private var waiters: [UUID: CheckedContinuation<Selection, any Error>] = [:]

    public init(connection: ServiceConnection, probe: IdentityProbe,
                now: @escaping @Sendable () -> ContinuousClock.Instant = { .now },
                tailscaleConnected: @escaping @Sendable () -> Bool = TailscaleStatus.isConnected,
                headStart: Duration = .milliseconds(1500),
                makeTransport: @escaping @Sendable (ServiceAddress) -> any ServiceTransport) {
        let all = [(AddressSlot.local, connection.local), (.second, connection.second)].compactMap { slot, address in
            address.map { Candidate(slot: slot, address: $0) }
        }
        candidates = all.filter { !$0.unencrypted } + all.filter(\.unencrypted)
        self.probe = probe
        self.now = now
        self.tailscaleConnected = tailscaleConnected
        self.headStart = headStart
        self.makeTransport = makeTransport
    }

    public var inUse: AddressSlot? {
        guard let remembered, remembered.generation == epoch.current,
              remembered.expires.map({ $0 > now() }) ?? true else { return nil }
        guard let candidate = candidates.first(where: { $0.slot == remembered.route.slot }),
              (try? SecretPolicy.check(candidate.address, sendsSecrets: true, tailscaleConnected: tailscaleConnected)) != nil else { return nil }
        return remembered.route.slot
    }

    public func resolve() async throws -> Route {
        for _ in 0..<2 {
            try Task.checkCancellation()
            guard let generation = epoch.current else { throw ServiceError.cancelled }
            if let remembered, remembered.generation == generation,
               remembered.expires.map({ $0 > now() }) ?? true,
               let candidate = candidates.first(where: { $0.slot == remembered.route.slot }) {
                if (try? SecretPolicy.check(candidate.address, sendsSecrets: true, tailscaleConnected: tailscaleConnected)) != nil {
                    guard generation == epoch.current else { continue }
                    return remembered.route
                }
                self.remembered = nil
            }
            let selection: Selection
            do {
                selection = try await waitForSelection(generation)
            } catch {
                try Task.checkCancellation()
                if generation != epoch.current { continue }
                throw error
            }
            try Task.checkCancellation()
            guard generation == epoch.current else { continue }
            guard selection.expires.map({ $0 > now() }) ?? true else { continue }
            guard let candidate = candidates.first(where: { $0.slot == selection.route.slot }) else { throw ServiceError.unreachable }
            if (try? SecretPolicy.check(candidate.address, sendsSecrets: true, tailscaleConnected: tailscaleConnected)) == nil {
                drop(selection.route)
                continue
            }
            guard generation == epoch.current else { continue }
            guard remembered?.route.id == selection.route.id else { continue }
            return selection.route
        }
        throw ServiceError.cancelled
    }

    private func waitForSelection(_ generation: UUID, excluding: AddressSlot? = nil) async throws -> Selection {
        let waiter = UUID()
        return try await withTaskCancellationHandler {
            try Task.checkCancellation()
            return try await withCheckedThrowingContinuation { continuation in
                wakeStaleWaiters()
                guard generation == epoch.current else {
                    continuation.resume(throwing: ServiceError.cancelled)
                    return
                }
                waiters[waiter] = continuation
                if running?.generation != generation {
                    running?.task.cancel()
                    let id = UUID()
                    let task = Task {
                        do { self.finish(id, .success(try await self.find(generation, excluding: excluding))) }
                        catch { self.finish(id, .failure(error)) }
                    }
                    running = (id, generation, excluding, task)
                }
            }
        } onCancel: {
            Task { await self.cancelWaiter(waiter) }
        }
    }

    private func cancelWaiter(_ id: UUID) {
        guard let waiter = waiters.removeValue(forKey: id) else { return }
        waiter.resume(throwing: CancellationError())
        if waiters.isEmpty { running?.task.cancel(); running = nil }
    }

    private func finish(_ id: UUID, _ result: Result<Selection, any Error>) {
        guard let running, running.id == id else { return }
        if case let .success(selection) = result, running.generation == epoch.current,
           selection.expires.map({ $0 > now() }) ?? true {
            remembered = (selection.route, running.generation, selection.expires)
        }
        self.running = nil
        let pending = waiters.values
        waiters.removeAll()
        for waiter in pending { waiter.resume(with: result) }
    }

    public nonisolated func invalidateNetwork() {
        epoch.invalidate()
        Task { await wakeStaleWaiters() }
    }
    public nonisolated func revoke() {
        epoch.invalidate(permanent: true)
        Task { await wakeStaleWaiters() }
    }
    private func wakeStaleWaiters() {
        guard let running, running.generation != epoch.current else { return }
        running.task.cancel()
        self.running = nil
        let pending = waiters.values
        waiters.removeAll()
        for waiter in pending { waiter.resume(throwing: ServiceError.cancelled) }
    }

    func drop(_ route: Route) {
        if remembered?.route.id == route.id, remembered?.generation == route.generation {
            remembered = nil
        }
    }

    func alternate(to route: Route) async throws -> Route {
        try Task.checkCancellation()
        guard route.generation == epoch.current else { throw ServiceError.cancelled }
        if let remembered, remembered.generation == route.generation,
           remembered.route.slot != route.slot,
           remembered.expires.map({ $0 > now() }) ?? true {
            return remembered.route
        }
        if let running, running.generation == route.generation {
            guard running.excluding == route.slot else { throw ServiceError.unreachable }
        } else {
            guard remembered?.route.id == route.id,
                  remembered?.generation == route.generation else { throw ServiceError.unreachable }
            drop(route)
        }
        let selection = try await waitForSelection(route.generation, excluding: route.slot)
        try Task.checkCancellation()
        guard route.generation == epoch.current, selection.route.slot != route.slot,
              selection.expires.map({ $0 > now() }) ?? true else { throw ServiceError.cancelled }
        return selection.route
    }

    private enum Event: Sendable { case answer(Int, (any Error)?), waited }

    private func find(_ generation: UUID, excluding: AddressSlot? = nil) async throws -> Selection {
        let choices = candidates.filter { $0.slot != excluding }.map { candidate in
            (candidate, GuardedTransport(base: makeTransport(candidate.address),
                                         permit: RoutePermit(epoch: epoch, generation: generation)))
        }
        guard !choices.isEmpty else { throw ServiceError.unreachable }
        return try await withThrowingTaskGroup(of: Event.self) { group in
            defer { group.cancelAll() }
            var started = 0, finished = 0
            var errors: [any Error] = []
            func startNext() {
                guard started < choices.count else { return }
                let index = started
                started += 1
                group.addTask { .answer(index, await self.problem(with: choices[index].0, transport: choices[index].1)) }
                if started < choices.count {
                    group.addTask { try await Task.sleep(for: self.headStart); return .waited }
                }
            }
            startNext()
            while let event = try await group.next() {
                guard generation == epoch.current else { throw ServiceError.cancelled }
                switch event {
                case .waited: startNext()
                case let .answer(index, nil):
                    let candidate = choices[index].0
                    try RoutePermit(epoch: epoch, generation: generation).check()
                    let expires = candidate.unencrypted ? now() + .seconds(5) : nil
                    let transport = EligibleTransport(base: choices[index].1, address: candidate.address,
                                                      expires: expires, now: now, tailscaleConnected: tailscaleConnected)
                    return Selection(route: Route(slot: candidate.slot, transport: transport, id: UUID(), generation: generation), expires: expires)
                case let .answer(_, error?):
                    finished += 1
                    errors.append(error)
                    if finished == choices.count { throw errors.max { Self.rank($0) < Self.rank($1) } ?? ServiceError.unreachable }
                    startNext()
                }
            }
            throw ServiceError.unreachable
        }
    }

    private func problem(with candidate: Candidate, transport: GuardedTransport) async -> (any Error)? {
        do {
            // A selected route must also be eligible to carry credentials later.
            try SecretPolicy.check(candidate.address, sendsSecrets: true, tailscaleConnected: tailscaleConnected)
            let request = ServiceRequest(method: "GET", path: probe.path, timeout: 10, sendsKey: false)
            let response = try await transport.send(request)
            guard probe.matches(response) else { return AddressRouterError.identityMismatch }
            try SecretPolicy.check(candidate.address, sendsSecrets: true, tailscaleConnected: tailscaleConnected)
            try transport.permit.check()
            return nil
        } catch let error as HTTPProbeError {
            switch error {
            case .status, .unexpectedResponse, .bodyTooLarge:
                return AddressRouterError.identityMismatch
            case .invalidRequest:
                return ServiceError.transportFailure(error)
            }
        } catch {
            return ServiceError.transportFailure(error)
        }
    }

    private static func rank(_ error: any Error) -> Int {
        guard let error = error as? ServiceError else { return error is AddressRouterError ? 1 : 0 }
        switch error {
        case .certificateChanged: return 7
        case .certificateUntrusted: return 6
        case .unencryptedPublic: return 5
        case .localNetworkBlocked: return 4
        case .tailscaleOff: return 3
        case .redirectBlocked: return 2
        default: return 0
        }
    }
}

private struct EligibleTransport: ServiceTransport {
    let base: GuardedTransport
    let address: ServiceAddress
    let expires: ContinuousClock.Instant?
    let now: @Sendable () -> ContinuousClock.Instant
    let tailscaleConnected: @Sendable () -> Bool

    func send(_ request: ServiceRequest) async throws -> ServiceResponse {
        try base.permit.check()
        guard expires.map({ $0 > now() }) ?? true else { throw ServiceError.cancelled }
        try SecretPolicy.check(address, sendsSecrets: request.sendsKey, tailscaleConnected: tailscaleConnected)
        return try await base.send(request)
    }
}
