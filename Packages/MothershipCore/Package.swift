// swift-tools-version: 6.0
import PackageDescription

let package = Package(
    name: "MothershipCore",
    platforms: [.iOS(.v17), .macOS(.v14)],
    products: [
        .library(name: "MothershipCore", targets: ["MothershipCore"])
    ],
    targets: [
        .target(name: "MothershipCore"),
        .testTarget(name: "MothershipCoreTests", dependencies: ["MothershipCore"])
    ]
)
