// swift-tools-version: 6.0
import PackageDescription

let package = Package(
    name: "SwiftDen",
    platforms: [
        .macOS("26.0")
    ],
    products: [
        .library(name: "SwiftDenCore", targets: ["SwiftDenCore"]),
        .executable(name: "SwiftDen", targets: ["SwiftDen"]),
        .executable(name: "SwiftDenPreviewProbe", targets: ["SwiftDenPreviewProbe"])
    ],
    targets: [
        .target(
            name: "SwiftDenCore",
            path: "Sources/SwiftDenCore"
        ),
        .executableTarget(
            name: "SwiftDen",
            dependencies: ["SwiftDenCore"],
            path: "Sources/SwiftDenApp"
        ),
        .executableTarget(
            name: "SwiftDenPreviewProbe",
            path: "Sources/SwiftDenPreviewProbe"
        ),
        .testTarget(
            name: "SwiftDenTests",
            dependencies: ["SwiftDenCore"],
            path: "Tests/SwiftDenTests"
        )
    ]
)
