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
    sleep "${settle:-4}"
    local id; id=$(.build/window_id "MacGPU-Z")
    [ -n "$id" ] || { echo "No window for $name"; kill $pid; return 1; }
    screencapture -x -l "$id" "$out/$name.png"
    echo "$name: $(ps -o rss=,%cpu= -p $pid) (KB, %CPU since launch)"
    kill $pid; wait $pid 2>/dev/null || true
}

capture this-mac-graphics
capture this-mac-sensors --tab sensors
capture sample-nvidia-graphics --sample nvidia
capture sample-nvidia-sensors --sample nvidia --tab sensors
capture sample-amd-graphics --sample amd
settle=30 capture sample-amd-sensors --sample amd --tab sensors -interval 0.5
capture sample-amd-advanced --sample amd --tab advanced
capture sample-amd-validation --sample amd --tab validation

# CPU seconds used in 20 seconds of live sampling at the default rate, after launch has settled.
"$app" --sample amd --tab sensors -interval 1 & pid=$!
sleep 5; before=$(ps -o time= -p $pid); sleep 20; after=$(ps -o time= -p $pid)
echo "CPU time over 20 s of sampling: $before to $after"
kill $pid; wait $pid 2>/dev/null || true

if [ -n "${CI:-}" ]; then   # changes a system setting, so only on a throwaway runner
    defaults write -g AppleInterfaceStyle Dark
    capture sample-dual-dark --sample dual
    capture sample-amd-sensors-dark --sample amd --tab sensors
    defaults delete -g AppleInterfaceStyle
fi
"$app" --sample amd --capture "$PWD/$out/app-screenshot-command.png"
