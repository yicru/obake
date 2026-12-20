<h1 align="center">
  <picture>
    <source media="(prefers-color-scheme: dark)" srcset="brand/mv-01/readme/lockup-dark.png">
    <img width="218" src="brand/mv-01/readme/lockup-light.png" alt="obake">
  </picture>
</h1>

<p align="center"><strong>A little ghost that tidies up your Mac’s menu bar.</strong></p>

<p align="center">
  <a href="#install"><img height="22" src="brand/mv-01/readme/macos.png" alt="macOS 26"></a>
  <a href="scripts/build-app-clt.sh"><img height="22" src="brand/mv-01/readme/arm64.png" alt="Apple silicon"></a>
  <a href="Package.swift"><img height="22" src="brand/mv-01/readme/swift.png" alt="Swift"></a>
  <a href="https://github.com/yicru/obake/actions/workflows/ci.yml"><img height="22" src="brand/mv-01/readme/ci.png" alt="CI workflow"></a>
</p>

<p align="center">
  <a href="#install"><strong>Install</strong></a> ·
  <a href="#how-it-works">Demo</a> ·
  <a href="docs/guide.md">Guide</a> ·
  <a href="README.ja.md">日本語</a>
</p>

<picture>
  <source media="(prefers-color-scheme: dark)" srcset="brand/mv-01/readme/hero-dark.png">
  <img width="100%" src="brand/mv-01/readme/hero-light.png" alt="Hide menu bar icons. Bring them back with a click. A wave of colored dots flows from the icons to the obake ghost.">
</picture>

## Features

<img src="brand/mv-01/readme/ghost.png" width="24" align="absmiddle" alt="Ghost"> &nbsp; **One click.** Hide the icons you rarely use and keep your favorites in sight.

<img src="brand/mv-01/readme/keys.png" width="24" align="absmiddle" alt="Keyboard"> &nbsp; **Your shortcut.** Bring icons back from any app with a key combination you choose.

<img src="brand/mv-01/readme/display.png" width="24" align="absmiddle" alt="Display"> &nbsp; **Automatic reset.** The divider resets when you connect or disconnect a display.

<img src="brand/mv-01/readme/globe.png" width="24" align="absmiddle" alt="Globe"> &nbsp; **English and Japanese.** The app follows your Mac’s language settings.

## How it works

<picture>
  <source media="(prefers-reduced-motion: reduce)" srcset="brand/mv-01/readme/toggle.png">
  <img width="100%" src="brand/mv-01/readme/toggle.gif" alt="Clicking the solid ghost hides six icons to the left of the divider. Clicking the outlined ghost brings them back. Wi-Fi, battery and the clock stay in place.">
</picture>
<p align="center"><em>Illustrated demo · The ghost becomes an outline when the icons are hidden.</em></p>

1. **Arrange.** Hold <kbd>⌘</kbd> and drag a movable icon to the left of the vertical divider. Keep the ghost and your everyday icons on the right.
2. **Try it.** In **Arrange & Recovery**, click **Try Hiding Now**. obake widens its own divider, pushing the icons on the left out of view.
3. **Bring them back.** Click **Show All Icons**. From now on, click the ghost to toggle the group. There’s no timer.

Right-click or Control-click the ghost to open its menu. Choose **How to Arrange…** to repeat the walkthrough. In **Settings… → Expansion**, keep the menu bar behavior or open hidden icons in a [floating bar or vertical list](docs/guide.md#choose-an-expansion-layout).

## Install

Requires an **Apple silicon Mac running macOS 26**.

### [Download](https://github.com/yicru/obake/releases/latest)

Once the first release is available, download `obake-<version>-arm64.zip`, unzip it and move **obake.app** to Applications. Quit any [older copy](docs/guide.md#coming-from-the-rust-preview) first. Open obake and look for the ghost in the menu bar.

Right-click the ghost and choose **Check for Updates…**. To check automatically, turn on **Automatically Check for Updates** in **Settings… → General**.

### Build from source

Apple’s **Command Line Tools 26.5 or later** are enough. Run `xcode-select --install` if you don’t have them.

1. Quit other menu bar managers, including the [Rust preview](docs/guide.md#coming-from-the-rust-preview).
2. [Download the source ZIP](https://github.com/yicru/obake/archive/refs/heads/main.zip) and unzip it, or clone this repository.
3. Open Terminal in the project folder and run the following commands.

```sh
swift test
./scripts/build-app-clt.sh
open build/obake.app
```

The first test run with the standalone tools downloads Sparkle, Swift Testing and SwiftSyntax. The [build script](scripts/build-app-clt.sh) creates an ad hoc signed arm64 app and [checks its signature, icons and translations](scripts/verify-app.sh). Look for the ghost in the menu bar. obake has no Dock icon.

## Shortcuts

| Action | Shortcut | Where |
| --- | --- | --- |
| Toggle icons | <kbd>⌃</kbd> <kbd>⌥</kbd> <kbd>⌘</kbd> <kbd>M</kbd> | Global default |
| End the trial | <kbd>Esc</kbd> | Arrange & Recovery |
| Open Settings | <kbd>⌘</kbd> <kbd>,</kbd> | obake window |
| Close the window | <kbd>⌘</kbd> <kbd>W</kbd> | obake window |
| Quit obake | <kbd>⌘</kbd> <kbd>Q</kbd> | obake window |

To change **Control + Option + Command + M**, right-click the ghost, choose **Settings… → Shortcut**, select modifiers and a letter, then click **Apply**. Letters follow the physical key positions on a US keyboard.

## Privacy

The default **Menu Bar** layout needs no additional permissions. It [resizes its own divider](macos/obake/Application.swift) and [registers your shortcut with macOS](macos/obake/HotKeys.swift). No layout needs Input Monitoring.

**Floating Bar** and **Vertical List** require Accessibility to list and open other apps’ menu items. Until you grant access, the panel offers **Open System Settings…** and **Show All**. Screen Recording is optional. With permission, obake captures each visible menu item just before folding, including at startup. Opening the panel can refresh the thumbnails. If a hidden item can’t be captured again, obake keeps its last thumbnail in memory until you show all icons. It uses app icons when images are unavailable and numbers items whose app it can’t identify. Images are never saved to disk or uploaded.

The app saves your layout, panel options, shortcut and whether you’ve seen the arrangement guide in local preferences. AppKit remembers the positions of the ghost and divider. Update checks contact GitHub via [Sparkle](https://sparkle-project.org/). Automatic checks are off by default.

## FAQ & troubleshooting

<details>
<summary><strong>Where did the ghost go?</strong></summary>

Reopen the same copy of **obake.app** in Finder. This restores the normal divider width and opens Settings. If the ghost is visible, right-click it and choose **Show All**.

</details>

<details>
<summary><strong>Why are some icons still missing after Show All?</strong></summary>

The normal menu bar can still run out of space behind the camera housing. Switch to Finder for shorter menus, choose **More Space** in Displays or try an external display. Then ⌘-drag the divider and ghost farther right. Some system icons stay in fixed positions.

</details>

<details>
<summary><strong>Can obake open at login?</strong></summary>

Quit obake, move **obake.app** to Applications and launch it from there. Turn on **Open at Login** in **Settings… → General**. macOS may [ask for approval](docs/guide.md#open-at-login). Login items may be unavailable with an ad hoc signature.

</details>

<details>
<summary><strong>Why did the shortcut stop working in obake or another app?</strong></summary>

Right-click the ghost and choose **Settings… → Shortcut**, or reopen the same **obake.app** in Finder. Press the registered shortcut. **Last received** updates only when obake gets the key press.

Settings warns about matching macOS shortcuts and registration errors. If a change fails, obake keeps the previous registration. Another app can still take the same shortcut without a warning. [Select a different combination](docs/guide.md#change-the-keyboard-shortcut), click **Apply** and test both apps. **Reset to Default** selects ⌃⌥⌘M.

</details>

## Roadmap

- [x] Add [release automation](docs/release.md) and signed Sparkle updates.
- [ ] Publish the first Developer ID signed, notarized ZIP and test an upgrade on a second Mac.
- [ ] Verify login item approval, relaunch and removal on a Mac.
- [ ] Check crowded menu bars, display changes and recovery with the [Mac test plan](docs/macos.md) (Japanese).

## Development

The standalone build and the [Xcode project](macos/obake.xcodeproj) use the same [AppKit and SwiftUI sources](macos/obake) and [Swift core](Sources/MenuBarCore). Run `swift test` with Swift 6 or later on Linux for the core and preference migration tests. macOS adds tests for all 156 shortcut combinations, system shortcuts and registration errors. [CI](.github/workflows/ci.yml) also checks both Mac build paths and the [legacy Rust implementation](crates).

[Design notes](docs/design.md) · [Research](docs/research.md) · [Rust test results](docs/legacy-rust.md) (Japanese)

## Credits & license

The name *obake* (おばけ) means “ghost” in Japanese. The [artwork](brand/README.md) pairs Archivo by Omnibus-Type with Inter by Rasmus Andersson. Both fonts use the [SIL Open Font License 1.1](brand/README.md#typography).

obake is licensed under the [MIT License](LICENSE). The Mac app bundles [Sparkle and its third-party notices](https://github.com/sparkle-project/Sparkle/blob/2.11.0/LICENSE).
