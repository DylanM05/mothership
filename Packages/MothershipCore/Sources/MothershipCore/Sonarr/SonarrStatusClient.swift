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
        if Task.isCancelled { throw ServiceError.cancelled }
        let response: ServiceResponse
        do {
            response = try await transport.send(ServiceRequest(path: "/api/v3/system/status"))
        } catch {
            if Task.isCancelled { throw ServiceError.cancelled }
            throw ServiceError.transportFailure(error)
        }
        if Task.isCancelled { throw ServiceError.cancelled }
        guard (200...299).contains(response.status) else { throw SonarrStatusError.httpStatus(response.status) }
        let status: SonarrSystemStatus
        do {
            status = try JSONDecoder().decode(SonarrSystemStatus.self, from: response.data)
        } catch {
            throw SonarrStatusError.badResponse
        }
        guard status.appName.lowercased() == "sonarr" else { throw SonarrStatusError.wrongService }
        guard Self.supportsVersion(status.version) else { throw SonarrStatusError.unsupportedVersion }
        return status
    }

    private static func supportsVersion(_ version: String) -> Bool {
        guard let first = version.split(separator: ".", omittingEmptySubsequences: false).first,
              !first.isEmpty,
              first.utf8.allSatisfy({ (UInt8(ascii: "0")...UInt8(ascii: "9")).contains($0) }),
              let major = Int(first) else {
            return false
        }
        return major >= 4
    }
}
