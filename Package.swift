// swift-tools-version: 6.0
import PackageDescription

let package = Package(
    name: "Sharply",
    platforms: [.macOS(.v14)],
    targets: [
        // Pure logic. No CoreGraphics display calls, so it can be tested without touching a screen.
        .target(name: "SharplyCore"),
        // The only place that talks to private CoreGraphics classes.
        .target(
            name: "VirtualDisplayBridge",
            linkerSettings: [.linkedFramework("CoreGraphics"), .linkedFramework("Foundation")]
        ),
        .executableTarget(name: "Sharply", dependencies: ["SharplyCore", "VirtualDisplayBridge"]),
        .testTarget(name: "SharplyTests", dependencies: ["Sharply", "SharplyCore", "VirtualDisplayBridge"]),
    ]
)
