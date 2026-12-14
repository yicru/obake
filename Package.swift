// swift-tools-version: 6.0
import Foundation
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

// Swift 6.3.3 ships Testing with CLT but doesn't pass the framework search path
// to swiftc. The framework and its interop library have separate install roots.
let clt = "/Library/Developer/CommandLineTools"
let developer = Context.environment["DEVELOPER_DIR"] ?? clt
let frameworks = "\(clt)/Library/Developer/Frameworks"
if developer == clt && FileManager.default.fileExists(atPath: "\(frameworks)/Testing.framework") {
    for target in package.targets where target.type == .test {
        target.swiftSettings = [.unsafeFlags(["-F", frameworks])]
        target.linkerSettings = [.unsafeFlags([
            "-F", frameworks,
            "-Xlinker", "-rpath", "-Xlinker", frameworks,
            "-Xlinker", "-rpath", "-Xlinker", "\(clt)/Library/Developer/usr/lib"
        ])]
    }
}
#endif
