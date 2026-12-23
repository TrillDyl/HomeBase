// swift-tools-version: 6.0
import PackageDescription

let package = Package(
    name: "HomeBase",
    platforms: [.macOS(.v15)],
    targets: [
        .target(name: "HomeBaseCore"),
        .executableTarget(name: "HomeBase", dependencies: ["HomeBaseCore"]),
        .testTarget(name: "HomeBaseCoreTests", dependencies: ["HomeBaseCore"]),
    ],
    swiftLanguageModes: [.v5]
)
