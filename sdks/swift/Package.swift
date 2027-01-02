// swift-tools-version: 6.0

import PackageDescription

let package = Package(
    name: "DoodStreamSDK",
    platforms: [
        .iOS(.v15),
        .macOS(.v12),
        .tvOS(.v15),
        .watchOS(.v9),
        .visionOS(.v1)
    ],
    products: [
        .library(
            name: "DoodStreamSDK",
            targets: ["DoodStreamSDK"]
        )
    ],
    targets: [
        .target(
            name: "DoodStreamSDK"
        ),
        .testTarget(
            name: "DoodStreamSDKTests",
            dependencies: ["DoodStreamSDK"]
        )
    ]
)
