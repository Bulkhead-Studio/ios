// swift-tools-version: 6.0
// MessanenCore: pure-Swift, zero-dependency SMS normalization, rule evaluation,
// hashed n-gram linear classifier, and Gemini prompt distiller.

import PackageDescription

let package = Package(
    name: "MessanenCore",
    platforms: [
        .iOS("26.0"),
        .macOS("15.0"),
    ],
    products: [
        .library(name: "MessanenCore", targets: ["MessanenCore"]),
        .executable(name: "messanen-distill", targets: ["MessanenDistillCLI"]),
    ],
    targets: [
        .target(
            name: "MessanenCore",
            path: "Sources/MessanenCore"
        ),
        .executableTarget(
            name: "MessanenDistillCLI",
            dependencies: ["MessanenCore"],
            path: "Sources/MessanenDistillCLI"
        ),
        .testTarget(
            name: "MessanenCoreTests",
            dependencies: ["MessanenCore"],
            path: "Tests/MessanenCoreTests"
        ),
    ]
)
