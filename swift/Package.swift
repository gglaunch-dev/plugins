// swift-tools-version: 5.9
import PackageDescription

let package = Package(
    name: "GGLaunch",
    platforms: [.iOS(.v15), .macOS(.v12), .tvOS(.v15), .visionOS(.v1)],
    products: [.library(name: "GGLaunch", targets: ["GGLaunch"])],
    targets: [
        .target(name: "GGLaunch"),
        .testTarget(name: "GGLaunchTests", dependencies: ["GGLaunch"]),
    ]
)
