public struct BuildInfo: Sendable {
    public let version: String
    public let build: String

    public init?(infoDictionary: [String: Any]) {
        guard let version = infoDictionary["CFBundleShortVersionString"] as? String,
              let build = infoDictionary["CFBundleVersion"] as? String,
              !version.isEmpty, !build.isEmpty else {
            return nil
        }
        self.version = version
        self.build = build
    }
}
