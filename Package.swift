// swift-tools-version:5.9
import PackageDescription

let package = Package(
    name: "tabtile",
    platforms: [.macOS(.v14)],
    targets: [
        // Pure logic: no macOS window calls, so it is easy to test.
        .target(name: "TileCore"),
        // Everything that talks to other apps.
        .target(name: "TileEngine", dependencies: ["TileCore"]),
        .executableTarget(name: "tabtile", dependencies: ["TileCore", "TileEngine"]),
        .testTarget(name: "TileCoreTests", dependencies: ["TileCore"]),
    ]
)
