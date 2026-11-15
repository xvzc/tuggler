// swift-tools-version: 6.0
import PackageDescription

let package = Package(
    name: "tile",
    platforms: [.macOS(.v15)],
    products: [
        .executable(name: "tile", targets: ["tile"]),
    ],
    dependencies: [
        .package(url: "https://github.com/dduan/TOMLDecoder", .upToNextMinor(from: "0.4.5")),
    ],
    targets: [
        .target(name: "TileCore"),
        .target(
            name: "TileConfig",
            dependencies: [
                "TileCore",
                .product(name: "TOMLDecoder", package: "TOMLDecoder"),
            ]
        ),
        .target(name: "TileRuntime", dependencies: ["TileCore", "TileConfig"]),
        .target(name: "TilePlatform", dependencies: ["TileCore"]),
        .executableTarget(
            name: "tile",
            dependencies: ["TilePlatform", "TileRuntime", "TileConfig", "TileCore"]
        ),
        .testTarget(name: "TileCoreTests", dependencies: ["TileCore"]),
        .testTarget(name: "TileConfigTests", dependencies: ["TileConfig", "TileCore"]),
        .testTarget(name: "TileRuntimeTests", dependencies: ["TileRuntime", "TileConfig", "TileCore"]),
    ],
    swiftLanguageModes: [.v6]
)
