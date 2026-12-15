#!/bin/bash
# Build and verify the exact two files to attach to a GitHub Release.
set +x
set -euo pipefail
cd "$(dirname "$0")/.."

fail() { echo "Release failed. $*" >&2; exit 1; }
secrets=(DEVELOPER_ID_P12_BASE64 DEVELOPER_ID_P12_PASSWORD
         ASC_KEY_ID ASC_ISSUER_ID ASC_PRIVATE_KEY SPARKLE_PRIVATE_KEY)
# Keep credentials out of child environments, including Swift package resolution.
export -n "${secrets[@]}"

dry=false
if [[ ${1:-} == --dry-run ]]; then
    dry=true
    shift
fi
[[ $# == 2 && $1 =~ ^v[0-9]+\.[0-9]+\.[0-9]+$ && $2 =~ ^[1-9][0-9]*$ ]] ||
    fail "Usage: scripts/release.sh [--dry-run] vMAJOR.MINOR.PATCH BUILD_NUMBER"
tag="$1"
version="${tag#v}"
build="$2"
if ! $dry; then
    missing=""
    for name in "${secrets[@]}"; do
        if [[ -z ${!name:-} ]]; then missing="$missing $name"; fi
    done
    [[ -z $missing ]] || fail "Missing secrets:$missing. See docs/release.md. Nothing published."
fi
[[ $(uname -m) == arm64 && $(uname -s) == Darwin ]] || fail "Use an Apple silicon Mac."
./scripts/build-app-clt.sh

umask 077
work="$(mktemp -d /tmp/obake-release.XXXXXXXX)"
keychain="$work/signing.keychain-db"
restore_search=(security list-keychains -d user -s)
remove_keychain() {
    "${restore_search[@]}" || return 1
    security delete-keychain "$keychain"
}
cleanup() {
    if [[ -e $keychain ]]; then remove_keychain || echo "Check keychain cleanup." >&2; fi
    rm -rf "$work"
}
trap cleanup EXIT

app="$work/obake.app"
ditto build/obake.app "$app"
plist="$app/Contents/Info.plist"
plutil -replace CFBundleShortVersionString -string "$version" "$plist"
plutil -replace CFBundleVersion -string "$build" "$plist"

# Sparkle 2.11 accepts a base64-encoded 32-byte Ed25519 seed on stdin.
if $dry; then SPARKLE_PRIVATE_KEY="$(openssl rand -base64 32)"; fi
public_key="$(printf '%s\n' "$SPARKLE_PRIVATE_KEY" | swift -e '
    import Foundation
    import CryptoKit
    guard let line = readLine(), let data = Data(base64Encoded: line), data.count == 32 else { exit(1) }
    let key = try Curve25519.Signing.PrivateKey(rawRepresentation: data)
    print(key.publicKey.rawRepresentation.base64EncodedString())
')" || fail "Invalid Sparkle seed."
if $dry; then
    plutil -replace SUPublicEDKey -string "$public_key" "$plist"
    signing=(--sign - --timestamp=none)
    destination=build/dry-run
else
    [[ $public_key == "$(plutil -extract SUPublicEDKey raw "$plist")" ]] ||
        fail "Sparkle key does not match SUPublicEDKey."
    # security -i accepts one command over stdin. Quote the import password
    # for its parser and never put passwords on the process command line.
    [[ $DEVELOPER_ID_P12_PASSWORD != *$'\n'* && $DEVELOPER_ID_P12_PASSWORD != *$'\r'* ]] ||
        fail "Use a single-line PKCS#12 password."
    password="${DEVELOPER_ID_P12_PASSWORD//\\/\\\\}"
    password="${password//\"/\\\"}"
    kc_password="$(openssl rand -hex 32)"
    printf '%s' "$DEVELOPER_ID_P12_BASE64" | base64 -D > "$work/identity.p12"
    # codesign still needs the keychain in the search list even with --keychain.
    # Save each quoted path as one argument, including paths containing spaces.
    security list-keychains -d user | sed -E 's/^[[:space:]]*"(.*)"$/\1/' > "$work/keychains"
    while IFS= read -r path; do
        restore_search+=("$path")
    done < "$work/keychains"
    printf 'create-keychain -p %s %s\n' "$kc_password" "$keychain" | security -i
    "${restore_search[@]}" "$(realpath "$keychain")"
    security set-keychain-settings -lut 3600 "$keychain"
    printf 'unlock-keychain -p %s %s\n' "$kc_password" "$keychain" | security -i
    printf 'import %s -k %s -P "%s" -T /usr/bin/codesign\n' "$work/identity.p12" "$keychain" "$password" |
        security -i >/dev/null 2>&1 || fail "Cannot import Developer ID identity."
    printf 'set-key-partition-list -S apple-tool:,apple:,codesign: -s -k %s %s\n' "$kc_password" "$keychain" |
        security -i >/dev/null
    identity="$(security find-identity -v -p codesigning "$keychain" |
        awk '/"Developer ID Application: / {print $2}')"
    [[ $identity =~ ^[0-9A-Fa-f]{40}$ ]] || fail "Expected one Developer ID Application identity."
    signing=(--sign "$identity" --keychain "$keychain" --timestamp)
    destination=build/release
fi

# Sign nested code inside out. No sandbox or hardened runtime exceptions.
framework="$app/Contents/Frameworks/Sparkle.framework"
sparkle="$framework/Versions/B"
for target in "$sparkle/XPCServices/Installer.xpc" "$sparkle/XPCServices/Downloader.xpc" \
              "$sparkle/Autoupdate" "$sparkle/Updater.app" "$framework" "$app"; do
    codesign --force --options runtime "${signing[@]}" "$target"
done
codesign --verify --deep --strict "$app"
codesign --display --verbose=4 "$app" 2>&1 | grep -F 'runtime)'

if ! $dry; then
    remove_keychain
    printf '%s\n' "$ASC_PRIVATE_KEY" > "$work/AuthKey.p8"
    ditto -c -k --keepParent "$app" "$work/submission.zip"
    xcrun notarytool submit "$work/submission.zip" --wait --timeout 30m \
        --key "$work/AuthKey.p8" --key-id "$ASC_KEY_ID" --issuer "$ASC_ISSUER_ID" \
        --output-format json > "$work/notary.json"
    [[ $(plutil -extract status raw "$work/notary.json") == Accepted ]] ||
        fail "Notarization failed. Check notarytool log for $(plutil -extract id raw "$work/notary.json")."
    xcrun stapler staple "$app"
fi

# Sign the final archive, which includes the ticket on the app itself.
name="obake-$version-arm64.zip"
archive="$work/$name"
ditto -c -k --sequesterRsrc --keepParent "$app" "$archive"
ditto -x -k "$archive" "$work/unpacked"
unpacked="$work/unpacked/obake.app"
codesign --verify --deep --strict "$unpacked"
if ! $dry; then
    xcrun stapler validate "$unpacked"
    spctl --assess --type execute --verbose=2 "$unpacked"
fi

sign_update() {
    printf '%s\n' "$SPARKLE_PRIVATE_KEY" |
        .build/artifacts/sparkle/Sparkle/bin/sign_update --ed-key-file - "$@"
}
signature="$(sign_update -p "$archive")"
sign_update --verify "$archive" "$signature"
bundle_id="$(plutil -extract CFBundleIdentifier raw "$plist")"
feed_url="$(plutil -extract SUFeedURL raw "$plist")"
[[ $feed_url == https://github.com/yicru/obake/releases/latest/download/appcast.xml ]] ||
    fail "Unexpected Sparkle feed URL."
feed="$work/appcast.xml"
cat > "$feed" <<XML
<?xml version="1.0" encoding="utf-8"?>
<rss version="2.0" xmlns:sparkle="http://www.andymatuschak.org/xml-namespaces/sparkle">
  <channel>
    <title>obake</title>
    <link>$feed_url</link>
    <sparkle:bundleIdentifier>$bundle_id</sparkle:bundleIdentifier>
    <item>
      <title>obake $version</title>
      <sparkle:version>$build</sparkle:version>
      <sparkle:shortVersionString>$version</sparkle:shortVersionString>
      <sparkle:minimumSystemVersion>$(plutil -extract LSMinimumSystemVersion raw "$plist")</sparkle:minimumSystemVersion>
      <enclosure url="${feed_url%/latest/download/*}/download/$tag/$name" type="application/octet-stream"
                 length="$(stat -f %z "$archive")" sparkle:edSignature="$signature"/>
    </item>
  </channel>
</rss>
XML
sign_update "$feed"
sign_update --verify "$feed"
xmllint --noout "$feed"
mkdir -p "$destination"
cp "$archive" "$feed" "$destination/"
echo "Verified $destination/$name and appcast.xml"
