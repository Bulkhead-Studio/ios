// swift-tools-version: 6.0
import PackageDescription

let package = Package(
    name: "Vitality",
    platforms: [.macOS(.v15)],
    products: [
        .executable(name: "vitality", targets: ["VitalityExec"])
    ],
    dependencies: [
        .package(url: "https://github.com/apple/swift-argument-parser.git", from: "1.5.0")
    ],
    targets: [
        .target(
            name: "VitalityCLI",
            dependencies: [
                .product(name: "ArgumentParser", package: "swift-argument-parser")
            ],
            path: "Sources/VitalityCLI",
            linkerSettings: [
                .linkedFramework("HealthKit"),
                .linkedFramework("WorkoutKit")
            ]
        ),
        .executableTarget(
            name: "VitalityExec",
            dependencies: ["VitalityCLI"],
            path: "Sources/VitalityExec",
            linkerSettings: [
                .unsafeFlags([
                    "-Xlinker", "-sectcreate",
                    "-Xlinker", "__TEXT",
                    "-Xlinker", "__info_plist",
                    "-Xlinker", "Resources/Info.plist"
                ])
            ]
        ),
        .testTarget(
            name: "VitalityTests",
            dependencies: ["VitalityCLI"],
            path: "Tests/VitalityTests"
        )
    ]
)
