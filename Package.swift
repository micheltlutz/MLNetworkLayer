// swift-tools-version: 6.2
// The swift-tools-version declares the minimum version of Swift required to build this package.

import PackageDescription

/// Comportamentos do modo de linguagem 7 adotados desde já.
let upcomingFeatures: [SwiftSetting] = [
    .enableUpcomingFeature("NonisolatedNonsendingByDefault"),
    .enableUpcomingFeature("InferIsolatedConformances"),
    .enableUpcomingFeature("ExistentialAny"),
    .enableUpcomingFeature("InternalImportsByDefault"),
    .enableUpcomingFeature("MemberImportVisibility")
]

let package = Package(
    name: "MLNetworkLayer",
    platforms: [
        .iOS(.v15),
        .macOS(.v12),
        .tvOS(.v15),
        .watchOS(.v8),
        .visionOS(.v1)
    ],
    products: [
        .library(
            name: "MLNetworkLayer",
            targets: ["MLNetworkLayer"])
    ],
    targets: [
        .target(
            name: "MLNetworkLayer",
            swiftSettings: upcomingFeatures
        ),
        .testTarget(
            name: "MLNetworkLayerTests",
            dependencies: ["MLNetworkLayer"],
            swiftSettings: upcomingFeatures
        )
    ]
)
