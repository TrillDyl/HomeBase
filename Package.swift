// swift-tools-version: 6.0
import PackageDescription

let package = Package(
    name: "HomeBase",
    platforms: [.macOS(.v15)],
    targets: [
        .target(name: "HomeBaseCore"),
        .executableTarget(name: "HomeBase", dependencies: ["HomeBaseCore"]),
        .target(name: "HomeBaseMCP", dependencies: ["HomeBaseCore"]),
        .executableTarget(name: "homebase-mcp", dependencies: ["HomeBaseMCP"]),
        .testTarget(name: "HomeBaseCoreTests", dependencies: ["HomeBaseCore"]),
        .testTarget(name: "HomeBaseMCPTests", dependencies: ["HomeBaseMCP"]),
    ],
    swiftLanguageModes: [.v5]
)
