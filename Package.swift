// swift-tools-version: 6.0
import PackageDescription

let package = Package(
    name: "SwiftPane",
    platforms: [
        .macOS("26.0")
    ],
    products: [
        .library(name: "SwiftPaneCore", targets: ["SwiftPaneCore"]),
        .executable(name: "SwiftPane", targets: ["SwiftPane"])
    ],
    targets: [
        .target(
            name: "SwiftPaneCore",
            path: "Sources/SwiftPaneCore"
        ),
        .executableTarget(
            name: "SwiftPane",
            dependencies: ["SwiftPaneCore"],
            path: "Sources/SwiftPaneApp"
        ),
        .testTarget(
            name: "SwiftPaneTests",
            dependencies: ["SwiftPaneCore"],
            path: "Tests/SwiftPaneTests"
        )
    ]
)
