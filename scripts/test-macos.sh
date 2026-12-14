#!/bin/bash
# The same Debug product is used for CI and the on-device checklist.
set -euo pipefail
cd "$(dirname "$0")/.."

xcodebuild -project macos/obake.xcodeproj -scheme obake -configuration Debug \
  -destination 'platform=macOS,arch=arm64' -derivedDataPath "$PWD/DerivedData" \
  CODE_SIGN_IDENTITY=- CODE_SIGN_STYLE=Manual build test

app="DerivedData/Build/Products/Debug/obake.app"
plist="$app/Contents/Info.plist"
plutil -lint "$plist"
test "$(plutil -extract CFBundleIdentifier raw "$plist")" = com.github.yicru.menubar-manager
test "$(plutil -extract CFBundleName raw "$plist")" = obake
test "$(plutil -extract CFBundleDisplayName raw "$plist")" = obake
test "$(plutil -extract LSUIElement raw "$plist")" = true
test "$(plutil -extract LSMultipleInstancesProhibited raw "$plist")" = true
test -s "$app/Contents/Resources/Assets.car"
lipo "$app/Contents/MacOS/obake" -verify_arch arm64
codesign --verify --deep --strict --verbose=2 "$app"
codesign --display --verbose=2 "$app" 2>&1 | grep -F 'Signature=adhoc'
