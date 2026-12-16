#!/bin/bash
# Apple Silicon, macOS 26 Command Line Tools. No Xcode project or actool.
set -euo pipefail
cd "$(dirname "$0")/.."

swift build -c release --arch arm64 --product obake \
    -Xlinker -dead_strip \
    -Xlinker -rpath -Xlinker @executable_path/../Frameworks
bin="$(swift build -c release --arch arm64 --show-bin-path)"

mkdir -p build
work="$(mktemp -d "$PWD/build/.obake.XXXXXX")"
trap 'rm -rf "$work"' EXIT
app="$work/obake.app"
resources="$app/Contents/Resources"
source_dir=macos/obake
assets="$source_dir/Assets.xcassets"
iconset="$work/AppIcon.iconset"
mkdir -p "$app/Contents/MacOS" "$resources" "$iconset"
install -m 755 "$bin/obake" "$app/Contents/MacOS/obake"
strip -x "$app/Contents/MacOS/obake"

# SwiftPM links the binary target but does not assemble an application.
sparkle=.build/artifacts/sparkle/Sparkle
mkdir -p "$app/Contents/Frameworks"
ditto "$sparkle/Sparkle.xcframework/macos-arm64_x86_64/Sparkle.framework" \
    "$app/Contents/Frameworks/Sparkle.framework"
cp "$sparkle/LICENSE" "$resources/Sparkle-LICENSE"
cp LICENSE "$resources/LICENSE"

# Read the same settings as the Xcode project.
config=macos/obake.xcconfig
bundle_id="$(awk '/^OBAKE_BUNDLE_ID / { print $3 }' "$config")"
version="$(awk '/^MARKETING_VERSION / { print $3 }' "$config")"
build="$(awk '/^CURRENT_PROJECT_VERSION / { print $3 }' "$config")"
plist="$app/Contents/Info.plist"
sed -e 's/[$](DEVELOPMENT_LANGUAGE)/en/g' \
    -e 's/[$](EXECUTABLE_NAME)/obake/g' \
    -e "s/[$](PRODUCT_BUNDLE_IDENTIFIER)/$bundle_id/g" \
    -e "s/[$](MARKETING_VERSION)/$version/g" \
    -e "s/[$](CURRENT_PROJECT_VERSION)/$build/g" \
    -e 's/[$](MACOSX_DEPLOYMENT_TARGET)/26.0/g' \
    "$source_dir/Info.plist" > "$plist"
if grep -F "\$(" "$plist"; then
    echo "Unresolved Info.plist build setting" >&2
    exit 1
fi
plutil -insert CFBundleIconFile -string AppIcon.icns "$plist"

for pt in 16 32 128 256 512; do
    cp "$assets/AppIcon.appiconset/icon-${pt}@1x.png" "$iconset/icon_${pt}x${pt}.png"
    cp "$assets/AppIcon.appiconset/icon-${pt}@2x.png" "$iconset/icon_${pt}x${pt}@2x.png"
done
iconutil -c icns -o "$resources/AppIcon.icns" "$iconset"

for name in menubar-normal menubar-folded; do
    cp "$assets/$name.imageset/$name-18@1x.png" "$resources/$name.png"
    cp "$assets/$name.imageset/$name-18@2x.png" "$resources/$name@2x.png"
done
cp -R "$source_dir"/Resources/*.lproj "$resources/"

codesign --force --sign - "$app"
test -s "$resources/AppIcon.icns"
./scripts/verify-app.sh "$app"

# Only replace the previous build once the new bundle has passed verification.
rm -rf build/obake.app
mv "$app" build/obake.app
echo "Built $PWD/build/obake.app"
