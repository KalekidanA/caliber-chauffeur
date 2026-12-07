// swift-tools-version:6.0
import PackageDescription

let package = Package(
    name: "CaliberCore",
    platforms: [.iOS(.v18), .macOS(.v14)],
    products: [
        .library(name: "CaliberCore", targets: ["CaliberCore"]),
    ],
    targets: [
        .target(name: "CaliberCore"),
        .testTarget(name: "CaliberCoreTests", dependencies: ["CaliberCore"]),
    ]
)
