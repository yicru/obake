#!/bin/bash
set -euo pipefail
app="${1:?supply the path to obake.app}"
plist="$app/Contents/Info.plist"
plutil -lint "$plist"
bundle_id="$(awk '/^OBAKE_BUNDLE_ID / { print $3 }' "$(dirname "$0")/../macos/obake.xcconfig")"
test -n "$bundle_id"
test "$(plutil -extract CFBundleIdentifier raw "$plist")" = "$bundle_id"
test -x "$app/Contents/Frameworks/Sparkle.framework/Sparkle"
# Xcode Debug links dependencies into a dylib behind a launcher stub.
linked="$app/Contents/MacOS/obake"
if [[ -f $linked.debug.dylib ]]; then linked="$linked.debug.dylib"; fi
echo "Linked libraries ($linked):"
otool -L "$linked"
# otool -L does not show delayed initialization on every SDK.
if command -v dyld_info >/dev/null; then
    dyld_info -linked_dylibs "$linked" | grep -E 'delay-init[[:space:]]+.*ScreenCaptureKit\.framework/'
fi
otool -L "$linked" | grep -F '@rpath/Sparkle.framework/'
# SwiftUI and Combine host and update the transient menus and settings.
otool -L "$linked" | grep -F '/SwiftUI.framework/'
if otool -L "$linked" | grep -E 'Observation|RealityKit|Metal\.framework|CoreImage\.framework'; then
    echo "Unexpected heavy framework linked into obake" >&2
    exit 1
fi
otool -l "$linked" | grep -F 'path @executable_path/../Frameworks '
test "$(plutil -extract SURequireSignedFeed raw "$plist")" = true
test "$(plutil -extract SURequireFeedBundleIdentifier raw "$plist")" = true
test "$(plutil -extract SUVerifyUpdateBeforeExtraction raw "$plist")" = true
test "$(plutil -extract CFBundleDevelopmentRegion raw "$plist")" = en
test "$(plutil -extract CFBundleName raw "$plist")" = obake
test "$(plutil -extract CFBundleDisplayName raw "$plist")" = obake
test "$(plutil -extract LSUIElement raw "$plist")" = true
test "$(plutil -extract LSMultipleInstancesProhibited raw "$plist")" = true
lipo "$app/Contents/MacOS/obake" -verify_arch arm64
codesign --verify --deep --strict --verbose=2 "$app"
codesign --display --verbose=2 "$app" 2>&1 | grep -F 'Signature=adhoc'

# Check the actual bundle without launching obake or registering a hot key.
swift - "$app" <<'SWIFT'
import AppKit

let path = URL(fileURLWithPath: CommandLine.arguments[1])
guard let bundle = Bundle(url: path) else { fatalError("Invalid app bundle") }
for name in ["menubar-normal", "menubar-folded"] {
    guard let image = bundle.image(forResource: NSImage.Name(name)),
          image.size == NSSize(width: 18, height: 18) else {
        fatalError("Missing or incorrectly sized template: \(name)")
    }
    if let png = bundle.url(forResource: name, withExtension: "png") {
        for (suffix, pixels) in [("", 18), ("@2x", 36)] {
            let file = png.deletingLastPathComponent().appendingPathComponent("\(name)\(suffix).png")
            let rep = try NSBitmapImageRep(data: Data(contentsOf: file))
            precondition(rep?.pixelsWide == pixels && rep?.pixelsHigh == pixels && rep?.hasAlpha == true)
        }
    }
}

func strings(_ language: String) throws -> [String: String] {
    let file = path.appendingPathComponent("Contents/Resources/\(language).lproj/Localizable.strings")
    let plist = try PropertyListSerialization.propertyList(from: Data(contentsOf: file), format: nil)
    guard let table = plist as? [String: String] else { fatalError("Invalid strings in \(file)") }
    return table
}
let english = try strings("en")
let japanese = try strings("ja")
precondition(english["menu.updates"] == "Check for Updates…" && japanese["menu.updates"] == "アップデートを確認…")
precondition(english["menu.restore"] == "Show All" && japanese["menu.restore"] == "通常幅に戻す")
precondition(english["settings.restore"] == "Show All Icons" && japanese["settings.restore"] == "すべてのアイコンを表示")
precondition(english["panel.retry"] == "Retry" && japanese["panel.retry"] == "再試行")
for table in [english, japanese] {
    precondition(table["panel.unavailable"] != nil && table["panel.empty"] != nil)
    precondition(table["panel.unavailable"] != table["panel.empty"])
}
for pane in ["expansion", "shortcut", "permissions", "arrange", "general"] {
    precondition(english["pane.\(pane)"] != nil, "Missing settings pane \(pane)")
}
precondition(english.keys == japanese.keys)
for (key, value) in english {
    let translation = japanese[key]!
    precondition(!value.isEmpty && !translation.isEmpty, "Missing text for \(key)")
    for token in ["%@", "%d"] {
        precondition(value.components(separatedBy: token).count == translation.components(separatedBy: token).count,
                     "Incompatible placeholders for \(key)")
    }
}
print("Verified both 18 pt templates and \(english.count) strings in English and Japanese.")
SWIFT
