// swift-tools-version: 5.9
import PackageDescription

let package = Package(
    name: "LemonDeepLink",
    platforms: [.iOS(.v15), .macOS(.v13)],
    products: [
        .library(name: "LemonDeepLink", targets: ["LemonDeepLink"])
    ],
    targets: [
        .target(name: "LemonDeepLink"),
        .testTarget(name: "LemonDeepLinkTests", dependencies: ["LemonDeepLink"])
    ]
)
