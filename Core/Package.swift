// swift-tools-version: 6.0
import PackageDescription

let package = Package(
    name: "VectorARCore",
    platforms: [.iOS(.v18), .macOS(.v15)],
    products: [
        .library(name: "VectorARCore", targets: ["VectorARCore"])
    ],
    targets: [
        .target(name: "VectorARCore"),
        .testTarget(name: "VectorARCoreTests", dependencies: ["VectorARCore"], exclude: ["Vernici"])
    ]
)
