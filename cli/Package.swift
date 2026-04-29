// swift-tools-version: 5.10

import PackageDescription

let package = Package(
    name: "AgentCore",
    platforms: [
        .macOS(.v14)
    ],
    products: [
        .library(name: "AgentCore", targets: ["AgentCore"])
    ],
    targets: [
        .target(name: "AgentCore"),
        .testTarget(
            name: "AgentCoreTests",
            dependencies: ["AgentCore"]
        )
    ]
)
