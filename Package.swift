// swift-tools-version: 5.9
import PackageDescription

let package = Package(
    name: "Snowfall",
    platforms: [
        .macOS(.v13)
    ],
    products: [
        .executable(name: "Snowfall", targets: ["Snowfall"])
    ],
    targets: [
        .target(
            name: "SnowfallCore",
            path: "Sources/SnowfallCore"
        ),
        .executableTarget(
            name: "Snowfall",
            dependencies: ["SnowfallCore"],
            path: "Sources/Snowfall",
            linkerSettings: [
                .linkedFramework("AppKit"),
                .linkedFramework("SwiftUI"),
                .linkedFramework("Metal"),
                .linkedFramework("MetalKit"),
                .linkedFramework("Carbon"),
                .linkedFramework("ServiceManagement")
            ]
        ),
        .testTarget(
            name: "SnowfallCoreTests",
            dependencies: ["SnowfallCore"],
            path: "Tests/SnowfallCoreTests"
        )
    ]
)
