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
    public struct Route: Sendable {
        public let slot: AddressSlot
        public let transport: any ServiceTransport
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
    private var remembered: (route: Route, generation: UUID, expires: ContinuousClock.Instant?)?
    private var running: (id: UUID, generation: UUID, task: Task<Route, any Error>)?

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
                    return remembered.route
                }
                self.remembered = nil
            }
            if running?.generation != generation {
                running?.task.cancel()
                running = (UUID(), generation, Task { try await find(generation) })
            }
            guard let pending = running else { throw ServiceError.cancelled }
            let result = await pending.task.result
            if running?.id == pending.id { running = nil }
            try Task.checkCancellation()
            guard generation == epoch.current else { continue }
            let route = try result.get()
            let unencrypted = candidates.contains { $0.slot == route.slot && $0.unencrypted }
            remembered = (route, generation, unencrypted ? now() + .seconds(5) : nil)
            return route
        }
        throw ServiceError.cancelled
    }

    public nonisolated func invalidateNetwork() { epoch.invalidate() }
    public nonisolated func revoke() {
        epoch.invalidate(permanent: true)
        Task { await stopChecking() }
    }
    private func stopChecking() { running?.task.cancel() }

    private enum Event: Sendable { case answer(Int, (any Error)?), waited }

    private func find(_ generation: UUID) async throws -> Route {
        let choices = candidates.map { candidate in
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
                    return Route(slot: choices[index].0.slot, transport: choices[index].1)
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
            return probe.matches(response) ? nil : AddressRouterError.identityMismatch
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
