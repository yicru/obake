#!/bin/bash
# Run in an isolated GUI session, after build-app-clt.sh. This test takes focus.
set -euo pipefail
cd "$(dirname "$0")/.."
work="$(mktemp -d "$PWD/build/.window.XXXXXX")"
trap 'rm -rf "$work"' EXIT
app="$work/WindowTests.app"
cp -R build/obake.app "$app"
bundle_id="$(plutil -extract CFBundleIdentifier raw "$app/Contents/Info.plist")"
plutil -replace CFBundleIdentifier -string "$bundle_id.window-tests" "$app/Contents/Info.plist"
bin="$(swift build -c release --arch arm64 --show-bin-path)"
swiftc -parse-as-library -D WINDOW_TEST -target arm64-apple-macosx26.0 \
    -Xlinker -delay_framework -Xlinker ScreenCaptureKit \
    -F "$app/Contents/Frameworks" -framework Sparkle -Xlinker -rpath -Xlinker @executable_path/../Frameworks \
    -I "$bin/Modules" "$bin"/MenuBarCore.build/*.o macos/obake/*.swift scripts/WindowTests.swift \
    -o "$app/Contents/MacOS/obake"
codesign --force --sign - "$app"
# Exercise the actual localized sidebar labels and permission warning in both languages.
for language in en ja; do
    open -a Finder "$work"
    log="$work/result-$language.log"
    open -W --stdout "$log" --stderr "$work/stderr-$language.log" "$app" --args -AppleLanguages "($language)"
    cat "$log"
    # open reports launch success, independently of the exit status of the app.
    if ! grep -Fxq "Sidebar layout passed ($language)" "$log" || ! grep -Fxq "Window tests passed" "$log"; then
        cat "$work/stderr-$language.log"
        exit 1
    fi
done
