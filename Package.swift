// swift-tools-version: 6.0
import PackageDescription

let package = Package(
    name: "tuggler",
    platforms: [.macOS(.v15)],
    products: [
        .executable(name: "tuggler", targets: ["tuggler"]),
    ],
    dependencies: [
        .package(url: "https://github.com/dduan/TOMLDecoder", .upToNextMinor(from: "0.4.5")),
    ],
    targets: [
        .target(name: "TugglerCore"),
        .target(
            name: "TugglerConfig",
            dependencies: [
                "TugglerCore",
                .product(name: "TOMLDecoder", package: "TOMLDecoder"),
            ]
        ),
        .target(name: "TugglerRuntime", dependencies: ["TugglerCore", "TugglerConfig"]),
        .target(name: "TugglerPlatform", dependencies: ["TugglerCore"]),
        .executableTarget(
            name: "tuggler",
            dependencies: ["TugglerPlatform", "TugglerRuntime", "TugglerConfig", "TugglerCore"]
        ),
        .testTarget(name: "TugglerCoreTests", dependencies: ["TugglerCore"]),
        .testTarget(name: "TugglerConfigTests", dependencies: ["TugglerConfig", "TugglerCore"]),
        .testTarget(name: "TugglerRuntimeTests", dependencies: ["TugglerRuntime", "TugglerConfig", "TugglerCore"]),
    ],
    swiftLanguageModes: [.v6]
)
