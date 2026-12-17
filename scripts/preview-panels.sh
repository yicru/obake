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
modes=(settings-mode1 settings-mode2 settings-mode3 settings-shortcut settings-shortcut-conflict
       settings-permissions settings-arrange settings-general)
if [[ "${1:-}" == --settings ]]; then
    shift
elif [[ "${1:-}" == --guidance ]]; then
    modes=(permission empty unavailable)
    shift
else
    modes=(list list-filter bar permission empty unavailable "${modes[@]}")
fi
case "${1:-}" in
    en|ja) set -- -AppleLanguages "($1)" ;;
    "") ;;
    *) echo "Usage: $0 [--settings|--guidance] [en|ja]" >&2; exit 2 ;;
esac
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
    for mode in "${modes[@]}"; do
        OBAKE_PREVIEW_PANEL="$mode" OBAKE_PREVIEW_APPEARANCE="$appearance" "$app" "$@" &
        pid=$!
        screencapture -x -m -T 3 "$out/$appearance-$mode.png"
        kill -0 "$pid"
        test -s "$out/$appearance-$mode.png"
        stop_preview
    done
done
