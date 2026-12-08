// swift-tools-version: 6.0
import PackageDescription

let package = Package(
    name: "PixelMe",
    platforms: [.macOS(.v14)],
    targets: [
        .target(name: "PixelMeCore"),
        .executableTarget(name: "PixelMe", dependencies: ["PixelMeCore"]),
        .testTarget(name: "PixelMeCoreTests", dependencies: ["PixelMeCore"]),
        .testTarget(name: "PixelMeTests", dependencies: ["PixelMe", "PixelMeCore"]),
    ]
)
