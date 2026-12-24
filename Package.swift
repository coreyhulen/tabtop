// swift-tools-version:5.9
import PackageDescription

let package = Package(
    name: "tabtop",
    platforms: [.macOS(.v14)],
    targets: [
        .target(name: "TileCore"),
        .target(name: "TileEngine", dependencies: ["TileCore"]),
        .target(name: "TabtopUI", dependencies: ["TileCore", "TileEngine"]),
        .executableTarget(name: "tabtop", dependencies: ["TileCore", "TileEngine"]),
        .executableTarget(name: "TabtopApp", dependencies: ["TabtopUI"]),
        .testTarget(name: "TileCoreTests", dependencies: ["TileCore"]),
        .testTarget(name: "TileEngineTests", dependencies: ["TileEngine", "TileCore"]),
        .testTarget(name: "TabtopUITests", dependencies: ["TabtopUI", "TileCore"]),
    ]
)
