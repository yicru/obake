#!/bin/bash
# Independent Xcode comparison build for CI.
set -euo pipefail
cd "$(dirname "$0")/.."

xcodebuild -project macos/obake.xcodeproj -scheme obake -configuration Debug \
  -destination 'platform=macOS,arch=arm64' -derivedDataPath "$PWD/DerivedData" \
  CODE_SIGN_IDENTITY=- CODE_SIGN_STYLE=Manual build test

app="DerivedData/Build/Products/Debug/obake.app"
test -s "$app/Contents/Resources/Assets.car"
./scripts/verify-app.sh "$app"
