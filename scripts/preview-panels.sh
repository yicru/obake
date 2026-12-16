#!/bin/bash
# Run in a logged-in Mac session with a clear desktop. Captures the main display.
set -euo pipefail
cd "$(dirname "$0")/.."
app=build/obake.app/Contents/MacOS/obake
test -x "$app" || { echo 'Build the ad hoc app with ./scripts/build-app-clt.sh first.' >&2; exit 1; }
if pgrep -x obake >/dev/null; then
    echo 'Quit the running copy of obake before taking previews.' >&2
    exit 1
fi
out="$(mktemp -d "$PWD/build/previews.XXXXXX")"
echo "Saving full main-display screenshots in $out"
pid=""
stop_preview() {
    if [[ -n "$pid" ]]; then
        kill "$pid" 2>/dev/null || true
        wait "$pid" 2>/dev/null || true
        pid=""
    fi
}
trap stop_preview EXIT
for appearance in light dark; do
    for mode in list list-filter bar permission empty settings-mode1 settings-mode2 settings-mode3; do
        OBAKE_PREVIEW_PANEL="$mode" OBAKE_PREVIEW_APPEARANCE="$appearance" "$app" &
        pid=$!
        screencapture -x -m -T 3 "$out/$appearance-$mode.png"
        kill -0 "$pid"
        test -s "$out/$appearance-$mode.png"
        stop_preview
    done
done
