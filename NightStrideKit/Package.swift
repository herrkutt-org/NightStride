// swift-tools-version: 6.0
import PackageDescription

let package = Package(
    name: "NightStrideKit",
    platforms: [.iOS(.v17), .macOS(.v14)],
    products: [
        .library(name: "NightStrideKit", targets: ["NightStrideKit"])
    ],
    targets: [
        .target(name: "NightStrideKit"),
        .testTarget(name: "NightStrideKitTests", dependencies: ["NightStrideKit"])
    ]
)
