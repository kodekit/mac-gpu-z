#!/bin/bash
# Captures every tab with real hardware and with both labelled samples, and measures idle cost.
set -euo pipefail
cd "$(dirname "$0")/.."
app=dist/MacGPU-Z.app/Contents/MacOS/MacGPU-Z
out=dist/screenshots
mkdir -p "$out"

capture() { # name, arguments...
    local name=$1; shift
    "$app" "$@" & local pid=$!
    sleep 6
    local id; id=$(swift scripts/window_id.swift "MacGPU-Z")
    [ -n "$id" ] || { echo "No window for $name"; kill $pid; return 1; }
    screencapture -x -l "$id" "$out/$name.png"
    echo "$name: $(ps -o rss=,%cpu= -p $pid) (KB, %CPU)"
    kill $pid; wait $pid 2>/dev/null || true
}

for tab in graphics sensors advanced validation; do
    capture "this-mac-$tab" --tab $tab
    capture "sample-nvidia-$tab" --tab $tab --sample nvidia
    capture "sample-amd-$tab" --tab $tab --sample amd
done
"$app" --sample amd --capture "$PWD/$out/app-screenshot-command.png"
ls -l "$out"
