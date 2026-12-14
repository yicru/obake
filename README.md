# obake

[日本語](README.ja.md)

**Hide menu bar icons. Bring them back with a click.** Drag the icons you use less often to the left of a divider. Click the ghost to tuck them away, then click again to show them.

![obake and a wave of colorful dots flowing from a Mac menu bar](brand/mv-01/readme-1920x1080.png)

obake runs on Apple silicon Macs with macOS 26. It changes the width of its own divider and leaves the arrangement up to you. It needs no Accessibility, Screen Recording, or Input Monitoring access. The app follows your Mac’s language settings and supports English and Japanese.

## Try the preview

Install Apple’s Command Line Tools 26.5 or later with `xcode-select --install` if needed. You can build with the standalone tools. Quit other menu bar managers, including the [legacy Rust version](crates), then run these commands from the repository root.

```sh
swift test
./scripts/build-app-clt.sh
open build/obake.app
```

The first test run with the standalone tools downloads Swift Testing and SwiftSyntax. The [build script](scripts/build-app-clt.sh) creates an ad hoc signed arm64 release build and checks the icons and both translations. There’s no notarized download yet.

1. **Arrange.** Hold ⌘ and drag one movable icon to the left of the vertical divider. Keep the ghost on the right, alongside the icons you want to see all the time.
2. **Try it.** Click **Try It** in the setup window. The ghost changes from solid to an outline. Check which icons disappeared.
3. **Bring them back.** Click **Show All and Finish**. From now on, click the ghost or press **⌃⌥⌘M** (Control + Option + Command + M) to toggle the icons.

Right-click or Control-click the ghost for **Show All**, **Settings…**, **How to Arrange…**, **Can’t See the Icon?**, and **Quit obake**. Choose **How to Arrange…** to repeat the setup.

## Can’t see the ghost?

**Reopen the same obake.app in Finder.** This resets the divider and opens Settings. From there you can also quit obake.

If the menu bar is still crowded, switch to Finder, choose **More Space** in Displays, or try an external display. Hold ⌘ and drag the divider and ghost farther right. Icons may still sit behind the camera housing if they don’t fit at the normal divider width.

See the [user guide](docs/guide.md) for keyboard shortcuts, login items, and migration from the Rust version.

## Development

- [MenuBarCore](Sources/MenuBarCore) contains the shared Swift code. Run `swift test` on Linux with Swift 6 or later for the eight core tests. macOS adds a ninth test covering 156 physical key combinations.
- The [SwiftUI and AppKit app](macos/obake) shares its sources and [artwork](brand/README.md) with the [Xcode project](macos/obake.xcodeproj). CI exercises both build paths. The image above is an illustration. On-device checks for the Swift UI and login behavior are pending.
- The hero uses [Archivo](https://fonts.google.com/specimen/Archivo) from Google Fonts under the [SIL Open Font License 1.1](https://github.com/google/fonts/blob/97b86ff6f36da243cc5de16185f9e82eebec2970/ofl/archivo/OFL.txt). See the [type settings and font sources](brand/README.md#typography).
- The [Mac test plan](docs/macos.md), [design notes](docs/design.md), and [research](docs/research.md) are in Japanese.
- The [legacy Rust implementation](crates) remains available for comparison with commit `de87550`. Run `cargo test --workspace --locked` or read the [original Mac test results](docs/legacy-rust.md) in Japanese.
