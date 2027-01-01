import Foundation

public struct ServiceResponse: Sendable {
    public let status: Int
    public let headers: [String: String]
    public let data: Data

    public init(status: Int, headers: [String: String] = [:], data: Data) {
        self.status = status
        self.headers = headers
        self.data = data
    }

    // The transport classifies the status before converting the response.
    init(http: HTTPURLResponse, data: Data) {
        let headers = http.allHeaderFields.reduce(into: [String: String]()) { fields, header in
            fields["\(header.key)".lowercased()] = "\(header.value)"
        }
        self.init(status: http.statusCode, headers: headers, data: data)
    }
}

extension ServiceResponse: CustomStringConvertible, CustomDebugStringConvertible, CustomReflectable {
    public var description: String { "ServiceResponse(details hidden)" }
    public var debugDescription: String { description }
    public var customMirror: Mirror { Mirror(self, children: []) }
}
