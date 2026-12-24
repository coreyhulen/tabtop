// swift-tools-version:5.9
import PackageDescription

let package = Package(
    name: "tabtile",
    platforms: [.macOS(.v14)],
    targets: [
        .target(name: "TileCore"),
        .target(name: "TileEngine", dependencies: ["TileCore"]),
        .target(name: "TabTileUI", dependencies: ["TileCore", "TileEngine"]),
        .executableTarget(name: "tabtile", dependencies: ["TileCore", "TileEngine"]),
        .executableTarget(name: "TabTileApp", dependencies: ["TabTileUI"]),
        .testTarget(name: "TileCoreTests", dependencies: ["TileCore"]),
        .testTarget(name: "TileEngineTests", dependencies: ["TileEngine", "TileCore"]),
        .testTarget(name: "TabTileUITests", dependencies: ["TabTileUI", "TileCore"]),
    ]
)
