// swift-tools-version:5.9
import PackageDescription

let package = Package(
    name: "AgentWheel",
    platforms: [.macOS(.v13)],
    targets: [
        .executableTarget(name: "AgentWheel", path: "Sources/AgentWheel"),
        .testTarget(name: "AgentWheelTests", dependencies: ["AgentWheel"])
    ],
    swiftLanguageVersions: [.v5]
)
