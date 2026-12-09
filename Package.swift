// swift-tools-version: 6.2
import PackageDescription

let package = Package(
    name: "MicBridge",
    platforms: [
        .macOS(.v14),
    ],
    products: [
        .executable(name: "MicBridge", targets: ["MicBridge"]),
    ],
    targets: [
        .target(
            name: "MicBridgeCore"
        ),
        .executableTarget(
            name: "MicBridge",
            dependencies: ["MicBridgeCore"]
        ),
        .testTarget(
            name: "MicBridgeTests",
            dependencies: ["MicBridgeCore"]
        ),
    ]
)
