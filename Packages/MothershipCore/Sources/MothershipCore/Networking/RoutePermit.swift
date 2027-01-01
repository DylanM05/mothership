import Foundation

/// Synchronous invalidation makes existing permits stale immediately.
final class RouteEpoch: @unchecked Sendable {
    private let lock = NSLock()
    private var value: UUID? = UUID()
    var current: UUID? { lock.withLock { value } }

    func invalidate(permanent: Bool = false) {
        lock.withLock { if value != nil { value = permanent ? nil : UUID() } }
    }
}

struct RoutePermit: Sendable {
    @TaskLocal static var active: RoutePermit?
    let epoch: RouteEpoch
    let generation: UUID

    func check() throws {
        guard epoch.current == generation, !Task.isCancelled else { throw ServiceError.cancelled }
    }
}

struct GuardedTransport: ServiceTransport {
    let base: any ServiceTransport
    let permit: RoutePermit

    func send(_ request: ServiceRequest) async throws -> ServiceResponse {
        try permit.check()
        return try await RoutePermit.$active.withValue(permit) {
            let response: ServiceResponse
            do {
                response = try await base.send(request)
            } catch {
                try permit.check()
                throw error
            }
            try permit.check()
            return response
        }
    }
}
