// swift-tools-version:6.0
import PackageDescription

let package = Package(
    name: "tributaries-ess",
    platforms: [.macOS(.v15), .iOS(.v18)],
    products: [
        .library(name: "EssComponent", targets: ["EssComponent"]),
        .executable(name: "ess", targets: ["EssApp"]),
    ],
    dependencies: [
        // The protocol: serving, registering, subscribing. It brings the generated
        // protocol code from the Buf Schema Registry, which
        // .swiftpm/configuration/registries.json tells SwiftPM how to find.
        .package(url: "https://github.com/nklein/tributaries-swift-kit.git", exact: "0.5.20261217"),
        .package(url: "https://github.com/apple/swift-argument-parser.git", from: "1.5.0"),
        .package(url: "https://github.com/apple/swift-log.git", from: "1.6.0"),
    ],
    targets: [
        // The simulation: species, creatures, and the payoff matrix. No UI, no gRPC.
        .target(name: "EssCore"),
        // The component: its spec, its simulation clock, and its view.
        .target(
            name: "EssComponent",
            dependencies: [
                "EssCore",
                .product(name: "TributariesKit", package: "tributaries-swift-kit"),
                .product(name: "TributariesUI", package: "tributaries-swift-kit"),
            ]
        ),
        // The standalone app: the command line, and a window per instance.
        .executableTarget(
            name: "EssApp",
            dependencies: [
                "EssComponent",
                .product(name: "TributariesKit", package: "tributaries-swift-kit"),
                .product(name: "TributariesUI", package: "tributaries-swift-kit"),
                .product(name: "ArgumentParser", package: "swift-argument-parser"),
                .product(name: "Logging", package: "swift-log"),
            ]
        ),
        .testTarget(name: "EssCoreTests", dependencies: ["EssCore"]),
        .testTarget(
            name: "EssComponentTests",
            dependencies: [
                "EssComponent", "EssCore",
                .product(name: "TributariesKit", package: "tributaries-swift-kit"),
                .product(name: "TributariesUI", package: "tributaries-swift-kit"),
            ]
        ),
    ]
)
