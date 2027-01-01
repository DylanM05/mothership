import Foundation

extension ServiceRequest {
    static func form(_ path: String, _ values: [String: String], method: String = "POST") -> Self {
        let allowed = CharacterSet.alphanumerics.union(CharacterSet(charactersIn: "-._~"))
        func encode(_ value: String) -> String { value.addingPercentEncoding(withAllowedCharacters: allowed) ?? "" }
        let text = values.keys.sorted().map { encode($0) + "=" + encode(values[$0] ?? "") }.joined(separator: "&")
        var request = Self(method: method, path: path, body: Data(text.utf8), timeout: 60)
        request.contentType = "application/x-www-form-urlencoded"
        return request
    }
}
