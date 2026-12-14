// swift-tools-version: 6.0
import PackageDescription

let package = Package(
    name: "MenuBarCore",
    platforms: [.macOS("26.0")],
    products: [
        .library(name: "MenuBarCore", targets: ["MenuBarCore"])
    ],
    targets: [
        .target(name: "MenuBarCore"),
        .testTarget(name: "MenuBarCoreTests", dependencies: ["MenuBarCore"])
    ]
)

#if os(macOS)
// The bundle script places resources in Bundle.main, as in the Xcode app.
package.products.append(.executable(name: "obake", targets: ["obake"]))
package.targets += [
    .executableTarget(
        name: "obake",
        dependencies: ["MenuBarCore"],
        path: "macos/obake",
        exclude: ["Info.plist", "Assets.xcassets", "Resources"],
        swiftSettings: [.swiftLanguageMode(.v5)]
    ),
    .testTarget(name: "KeyBindingTests", dependencies: ["obake", "MenuBarCore"], path: "macos/Tests")
]
#endif
