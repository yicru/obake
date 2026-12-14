#!/bin/bash
# Mac 上で試すためのローカル署名。公証やログイン項目の登録は行わない。
set -euo pipefail
cd "$(dirname "$0")/.."

target=aarch64-apple-darwin
output="$PWD/target"
app="$output/Menubar Manager.app"
cargo build --target "$target" --target-dir "$output" --locked
plutil -lint macos/Info.plist
mkdir -p "$app/Contents/MacOS"
install -m 644 macos/Info.plist "$app/Contents/Info.plist"
install -m 755 "$output/$target/debug/menubar-manager" "$app/Contents/MacOS/menubar-manager"
codesign --force --sign - --timestamp=none "$app"
codesign --verify --strict "$app"
printf '%s\n' "$app"
