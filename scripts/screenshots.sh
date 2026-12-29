#!/bin/bash
# Captures the main screens with this Mac's hardware and with labelled samples, and prints memory and CPU use.
set -euo pipefail
cd "$(dirname "$0")/.."
app=dist/MacGPU-Z.app/Contents/MacOS/MacGPU-Z
out=dist/screenshots
mkdir -p "$out"
swiftc scripts/window_id.swift -o .build/window_id

capture() { # name, arguments...
    local name=$1; shift
    "$app" "$@" & local pid=$!
    sleep 6
    local id; id=$(.build/window_id "MacGPU-Z")
    [ -n "$id" ] || { echo "No window for $name"; kill $pid; return 1; }
    screencapture -x -l "$id" "$out/$name.png"
    echo "$name: $(ps -o rss=,%cpu= -p $pid) (KB, %CPU)"
    kill $pid; wait $pid 2>/dev/null || true
}

capture this-mac-graphics
capture this-mac-sensors --tab sensors
capture sample-nvidia-graphics --sample nvidia
capture sample-nvidia-sensors --sample nvidia --tab sensors
capture sample-amd-graphics --sample amd
capture sample-amd-sensors --sample amd --tab sensors
capture sample-amd-advanced --sample amd --tab advanced
capture sample-amd-validation --sample amd --tab validation
capture sample-dual-dark --sample dual -AppleInterfaceStyle Dark
"$app" --sample amd --capture "$PWD/$out/app-screenshot-command.png"
