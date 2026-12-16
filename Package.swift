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
package.dependencies.append(.package(url: "https://github.com/sparkle-project/Sparkle", exact: "2.11.0"))
// The bundle script places resources in Bundle.main, as in the Xcode app.
package.products.append(.executable(name: "obake", targets: ["obake"]))
package.targets += [
    .executableTarget(
        name: "obake",
        dependencies: ["MenuBarCore", .product(name: "Sparkle", package: "Sparkle")],
        path: "macos/obake",
        exclude: ["Info.plist", "Assets.xcassets", "Resources"],
        swiftSettings: [.swiftLanguageMode(.v5)],
        // Only panel snapshots need ScreenCaptureKit. Match the Xcode app target.
        linkerSettings: [.unsafeFlags(["-Xlinker", "-delay_framework", "-Xlinker", "ScreenCaptureKit"])]
    ),
    .testTarget(name: "KeyBindingTests", dependencies: ["obake", "MenuBarCore"], path: "macos/Tests")
]

// CLT 26.5 omits the framework search path from SwiftPM's generated test
// runner. Adding -F to the test targets alone builds a runner that runs zero
// tests. Give both the tests and the runner the official Testing module.
let clt = "/Library/Developer/CommandLineTools"
if (Context.environment["DEVELOPER_DIR"] ?? clt) == clt,
   FileManager.default.fileExists(atPath: "\(clt)/Library/Developer/Frameworks/Testing.framework") {
    package.dependencies.append(.package(url: "https://github.com/swiftlang/swift-testing.git", exact: "6.3.2"))
    let libraries = "\(clt)/Library/Developer/usr/lib"
    let tests = package.targets.filter { $0.type == .test }
    for test in tests {
        test.dependencies.append(.product(name: "Testing", package: "swift-testing"))
    }
    // One test executable links both test targets and CLT's lib_TestingInterop.
    tests.first?.linkerSettings = [.unsafeFlags([
        "-L", libraries, "-Xlinker", "-rpath", "-Xlinker", libraries
    ])]
}
#endif
