// swift-tools-version: 6.0
import PackageDescription

let package = Package(
    name: "AlloyPlay",
    platforms: [
        .macOS(.v14)
    ],
    products: [
        .library(name: "AlloyPlayCore", targets: ["AlloyPlayCore"]),
        .library(name: "AlloyPlayUI", targets: ["AlloyPlayUI"]),
        .executable(name: "alloyplay", targets: ["AlloyPlayCLI"])
    ],
    targets: [
        .target(
            name: "AlloyPlayCore",
            path: "Sources/AlloyPlayCore"
        ),
        .target(
            name: "AlloyPlayUI",
            dependencies: ["AlloyPlayCore"],
            path: "Sources/AlloyPlayUI"
        ),
        .executableTarget(
            name: "AlloyPlayCLI",
            dependencies: ["AlloyPlayCore"],
            path: "Sources/AlloyPlayCLI"
        ),
        .testTarget(
            name: "AlloyPlayCoreTests",
            dependencies: ["AlloyPlayCore"],
            path: "Tests/AlloyPlayCoreTests"
        )
    ]
)
