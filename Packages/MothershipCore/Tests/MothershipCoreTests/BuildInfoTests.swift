import MothershipCore
import Testing

@Test func readsVersionAndBuildSeparately() throws {
    let info = try #require(BuildInfo(infoDictionary: [
        "CFBundleShortVersionString": "1.2.0",
        "CFBundleVersion": "42.1"
    ]))

    #expect(info.version == "1.2.0")
    #expect(info.build == "42.1")
}

@Test func hidesIncompleteBuildInformation() {
    #expect(BuildInfo(infoDictionary: ["CFBundleVersion": "42"]) == nil)
    #expect(BuildInfo(infoDictionary: ["CFBundleShortVersionString": "1.2.0"]) == nil)
    #expect(BuildInfo(infoDictionary: [
        "CFBundleShortVersionString": "1.2.0",
        "CFBundleVersion": ""
    ]) == nil)
}
