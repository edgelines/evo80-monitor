// swift-tools-version: 6.0
import PackageDescription

let package = Package(
    name: "EVO80Monitor",
    platforms: [.macOS(.v15)],
    targets: [
        .target(name: "ChatterCore"),
        .executableTarget(name: "EVO80Monitor", dependencies: ["ChatterCore"]),
        .testTarget(name: "ChatterCoreTests", dependencies: ["ChatterCore"]),
    ]
)
