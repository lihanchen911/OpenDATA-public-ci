// swift-tools-version: 5.9
import PackageDescription

let package = Package(
    name: "OpenDATACore",
    platforms: [.iOS(.v16), .macOS(.v13)],
    products: [
        .library(name: "OpenDATACore", targets: ["OpenDATACore"])
    ],
    targets: [
        .target(name: "OpenDATACore"),
        .testTarget(name: "OpenDATACoreTests", dependencies: ["OpenDATACore"])
    ]
)
