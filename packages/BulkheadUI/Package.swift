// swift-tools-version: 6.0
import PackageDescription

let package = Package(
    name: "BulkheadUI",
    platforms: [.iOS(.v18), .macOS(.v15), .watchOS(.v11)],
    products: [
        .library(name: "BulkheadUI", targets: ["BulkheadUI"])
    ],
    dependencies: [
        .package(path: "../BulkheadCore")
    ],
    targets: [
        .target(name: "BulkheadUI", dependencies: ["BulkheadCore"]),
        .testTarget(name: "BulkheadUITests", dependencies: ["BulkheadUI"])
    ]
)
