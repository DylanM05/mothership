import Foundation

public struct SonarrSystemStatus: Decodable, Equatable, Sendable {
    public let appName: String
    public let version: String
}

public enum SonarrStatusError: Error, Equatable, Sendable {
    case httpStatus(Int)
    case badResponse
    case wrongService
    case unsupportedVersion
}

/// Reads the authenticated system status from Sonarr v4 or later.
public struct SonarrStatusClient: Sendable {
    private let transport: any ServiceTransport

    /// The transport must already target an approved address whose service identity has
    /// been verified. It is responsible for safely applying the Sonarr API key.
    public init(transport: any ServiceTransport) {
        self.transport = transport
    }

    public func status() async throws -> SonarrSystemStatus {
        let response: ServiceResponse
        do {
            response = try await transport.send(ServiceRequest(path: "/api/v3/system/status"))
        } catch {
            throw ServiceError.transportFailure(error)
        }
        guard (200...299).contains(response.status) else { throw SonarrStatusError.httpStatus(response.status) }
        let status: SonarrSystemStatus
        do {
            status = try JSONDecoder().decode(SonarrSystemStatus.self, from: response.data)
        } catch {
            throw SonarrStatusError.badResponse
        }
        guard status.appName.lowercased() == "sonarr" else { throw SonarrStatusError.wrongService }
        let major = status.version.split(separator: ".").first.flatMap { Int($0) } ?? 0
        guard major >= 4 else { throw SonarrStatusError.unsupportedVersion }
        return status
    }
}
