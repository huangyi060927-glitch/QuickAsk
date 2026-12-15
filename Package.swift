// swift-tools-version:5.9
import PackageDescription

let package = Package(
    name: "QuickAsk",
    platforms: [.macOS(.v14)],
    products: [
        .library(name: "QuickAskCore", targets: ["QuickAskCore"]),
        .executable(name: "QuickAsk", targets: ["QuickAsk"])
    ],
    targets: [
        .target(
            name: "QuickAskCore",
            path: "Sources/QuickAskCore",
            linkerSettings: [
                .linkedFramework("AppKit"),
                .linkedFramework("Carbon"),
                .linkedFramework("Combine"),
                .linkedFramework("Security")
            ]
        ),
        .executableTarget(
            name: "QuickAsk",
            dependencies: ["QuickAskCore"],
            path: "Sources/QuickAsk",
            linkerSettings: [
                .linkedFramework("AppKit"),
                .linkedFramework("Carbon"),
                .linkedFramework("SwiftUI")
            ]
        ),
        .testTarget(
            name: "QuickAskTests",
            dependencies: ["QuickAskCore"],
            path: "Tests/QuickAskTests",
            linkerSettings: [
                .linkedFramework("AppKit"),
                .linkedFramework("Carbon")
            ]
        )
    ]
)
