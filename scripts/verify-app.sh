#!/bin/bash
set -euo pipefail
app="${1:?supply the path to obake.app}"
plist="$app/Contents/Info.plist"
plutil -lint "$plist"
test "$(plutil -extract CFBundleIdentifier raw "$plist")" = com.github.yicru.menubar-manager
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
precondition(bundle.localizedString(forKey: "menu.restore", value: nil, table: nil) == "通常幅に戻す")
print("Verified both 18 pt templates and Japanese menu strings.")
SWIFT
