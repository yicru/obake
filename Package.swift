// swift-tools-version: 6.0
import PackageDescription

let package = Package(
    name: "MenuBarCore",
    products: [
        .library(name: "MenuBarCore", targets: ["MenuBarCore"])
    ],
    targets: [
        .target(name: "MenuBarCore"),
        .testTarget(name: "MenuBarCoreTests", dependencies: ["MenuBarCore"])
    ]
)
