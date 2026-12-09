// swift-tools-version: 6.2
import PackageDescription

let package = Package(
    name: "MicHop",
    platforms: [
        .macOS(.v14),
    ],
    products: [
        .executable(name: "MicHop", targets: ["MicHop"]),
    ],
    targets: [
        .target(
            name: "MicHopCore"
        ),
        .executableTarget(
            name: "MicHop",
            dependencies: ["MicHopCore"]
        ),
        .executableTarget(
            name: "MicHopBench",
            dependencies: ["MicHopCore"]
        ),
        .testTarget(
            name: "MicHopTests",
            dependencies: ["MicHopCore"]
        ),
    ]
)
