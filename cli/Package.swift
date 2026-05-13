// swift-tools-version: 5.10

import PackageDescription

let package = Package(
    name: "AgentCore",
    platforms: [
        .macOS(.v14)
    ],
    products: [
        .library(name: "AgentCore", targets: ["AgentCore"]),
        .executable(name: "AUCEvals", targets: ["AUCEvals"])
    ],
    targets: [
        .target(name: "AgentCore"),
        .executableTarget(
            name: "AUCEvals",
            dependencies: ["AgentCore"]
        ),
        .testTarget(
            name: "AgentCoreTests",
            dependencies: ["AgentCore"]
        )
    ]
)
