import Foundation

/// Sends requests through an identity-checked address and recovers safe reads when it becomes unreachable.
public struct RoutedTransport: ServiceTransport {
    private let router: AddressRouter

    public init(router: AddressRouter) { self.router = router }

    public func send(_ request: ServiceRequest) async throws -> ServiceResponse {
        let route = try await router.resolve()
        do {
            return try await route.transport.send(request)
        } catch ServiceError.unreachable {
            guard request.canReplay, request.timeout <= 15 else {
                await router.drop(route)
                throw ServiceError.unreachable
            }
            let alternate = try await router.alternate(to: route)
            do {
                return try await alternate.transport.send(request)
            } catch ServiceError.unreachable {
                await router.drop(alternate)
                throw ServiceError.unreachable
            }
        }
    }
}
