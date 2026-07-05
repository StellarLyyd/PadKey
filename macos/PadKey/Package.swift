// swift-tools-version: 5.9

import PackageDescription

let package = Package(
    name: "padkey",
    platforms: [
        .macOS(.v13)
    ],
    products: [
        .executable(name: "padkey", targets: ["padkey"]),
        .executable(name: "padkeyd", targets: ["padkeyd"]),
        .executable(name: "padkeyctl", targets: ["padkeyctl"]),
        .library(name: "PadKeyDaemonCore", targets: ["PadKeyDaemonCore"])
    ],
    targets: [
        .target(
            name: "PadKeyDaemonCore",
            path: "Sources/PadKeyDaemonCore"
        ),
        .executableTarget(
            name: "padkey",
            dependencies: ["PadKeyDaemonCore"],
            path: "Sources/padkey"
        ),
        .executableTarget(
            name: "padkeyd",
            dependencies: ["PadKeyDaemonCore"],
            path: "Sources/padkeyd"
        ),
        .executableTarget(
            name: "padkeyctl",
            dependencies: ["PadKeyDaemonCore"],
            path: "Sources/padkeyctl"
        ),
        .testTarget(
            name: "padkeyTests",
            dependencies: ["padkey", "PadKeyDaemonCore"],
            path: "Tests/padkeyTests"
        )
    ]
)
