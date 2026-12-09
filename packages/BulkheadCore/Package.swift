// swift-tools-version: 6.0
import PackageDescription

let package = Package(
    name: "BulkheadCore",
    platforms: [.iOS(.v18), .macOS(.v15), .watchOS(.v11)],
    products: [
        .library(name: "BulkheadCore", targets: ["BulkheadCore"])
    ],
    targets: [
        .target(name: "BulkheadCore"),
        .testTarget(name: "BulkheadCoreTests", dependencies: ["BulkheadCore"])
    ]
)
