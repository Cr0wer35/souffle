// swift-tools-version: 6.0
import PackageDescription

let package = Package(
    name: "Souffle",
    platforms: [.macOS(.v14)],
    dependencies: [
        // Animations vectorielles (icônes vivantes, mascotte, célébrations). Version précompilée : les sources de
        // Lottie utilisent des macros SwiftUI absentes sans Xcode. Version figée : mise à jour volontaire.
        .package(url: "https://github.com/airbnb/lottie-spm", exact: "4.6.1"),
    ],
    targets: [
        // Logique pure, sans AppKit : testable.
        .target(name: "SouffleCore", path: "Sources/SouffleCore"),
        // Stockage des réunions sur disque (SQLite du système, sans dépendance) : séparé pour tester la suppression.
        .target(name: "SouffleStorage", dependencies: ["SouffleCore"], path: "Sources/SouffleStorage"),
        .executableTarget(
            name: "Souffle",
            dependencies: ["SouffleCore", "SouffleStorage", .product(name: "Lottie", package: "lottie-spm")],
            path: "Sources/Souffle",
            linkerSettings: [
                .linkedFramework("Carbon"),
                // Lottie.framework est embarqué dans Contents/Frameworks par scripts/bundle.sh.
                .unsafeFlags(["-Xlinker", "-rpath", "-Xlinker", "@executable_path/../Frameworks"]),
            ]
        ),
        .testTarget(name: "SouffleCoreTests", dependencies: ["SouffleCore"], path: "Tests/SouffleCoreTests"),
        .testTarget(name: "SouffleStorageTests", dependencies: ["SouffleStorage", "SouffleCore"], path: "Tests/SouffleStorageTests"),
    ]
)
