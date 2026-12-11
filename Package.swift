// swift-tools-version: 6.0
import PackageDescription

let package = Package(
    name: "Souffle",
    platforms: [.macOS(.v14)],
    targets: [
        // Logique pure, sans AppKit : testable.
        .target(name: "SouffleCore", path: "Sources/SouffleCore"),
        .executableTarget(
            name: "Souffle",
            dependencies: ["SouffleCore"],
            path: "Sources/Souffle",
            linkerSettings: [.linkedFramework("Carbon")]
        ),
        .testTarget(name: "SouffleCoreTests", dependencies: ["SouffleCore"], path: "Tests/SouffleCoreTests"),
    ]
)
