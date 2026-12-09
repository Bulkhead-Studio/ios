// swift-tools-version: 6.0
// MessanenCore: pure-Swift, zero-network SMS normalization, rule evaluation, and
// hashed n-gram linear classifier. MessanenAI: on-device Apple Intelligence (FoundationModels)
// bridge shared between the main iOS app and messanen-eval (never linked by MessanenFilter).

import PackageDescription

let package = Package(
    name: "MessanenCore",
    platforms: [
        .iOS("26.0"),
        .macOS("15.0"),
    ],
    products: [
        .library(name: "MessanenCore", targets: ["MessanenCore"]),
        .library(name: "MessanenAI", targets: ["MessanenAI"]),
        .executable(name: "messanen-eval", targets: ["MessanenEvalCLI"]),
    ],
    targets: [
        .target(
            name: "MessanenCore",
            path: "Sources/MessanenCore"
        ),
        .target(
            name: "MessanenAI",
            dependencies: ["MessanenCore"],
            path: "Sources/MessanenAI"
        ),
        .executableTarget(
            name: "MessanenEvalCLI",
            dependencies: ["MessanenCore", "MessanenAI"],
            path: "Sources/MessanenEvalCLI"
        ),
        .testTarget(
            name: "MessanenCoreTests",
            dependencies: ["MessanenCore", "MessanenAI"],
            path: "Tests/MessanenCoreTests"
        ),
    ]
)
