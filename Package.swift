// swift-tools-version: 6.2
// The swift-tools-version declares the minimum version of Swift required to build this package.

import PackageDescription

let package = Package(
    name: "fastcalc",
    defaultLocalization: "en",
    platforms: [
        .macOS(.v12)
    ],
    products: [
        .library(name: "FastCalcCore", targets: ["FastCalcCore"]),
        .library(name: "FastCalcUI", targets: ["FastCalcUI"]),
        .executable(name: "fastcalc", targets: ["fastcalc"])
    ],
    dependencies: [
        // Required with Command Line Tools, where the Testing module is otherwise unavailable.
        .package(url: "https://github.com/apple/swift-testing.git", from: "0.12.0"),
    ],
    targets: [
        .target(
            name: "FastCalcCore"
        ),
        .target(
            name: "FastCalcUI",
            dependencies: ["FastCalcCore"]
        ),
        .executableTarget(
            name: "fastcalc",
            dependencies: ["FastCalcUI"],
            resources: [
                .process("Resources")
            ]
        ),
        .testTarget(
            name: "FastCalcCoreTests",
            dependencies: [
                "FastCalcCore",
                "FastCalcUI",
                .product(name: "Testing", package: "swift-testing"),
            ]
        ),
    ]
)
