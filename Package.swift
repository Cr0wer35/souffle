// swift-tools-version: 6.0
import PackageDescription

let package = Package(
    name: "Souffle",
    platforms: [.macOS(.v14)],
    targets: [
        .executableTarget(
            name: "Souffle",
            path: "Sources/Souffle",
            linkerSettings: [.linkedFramework("Carbon")]
        )
    ]
)
