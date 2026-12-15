#!/usr/bin/env bash
# Screenshots of the launcher's states (needs a display; uses xvfb-run).
#   GODOT=/path/to/godot launcher/tools/run_launcher_shots.sh <LastLight.exe> <out dir>
set -uo pipefail
here="$(cd "$(dirname "$0")/.." && pwd)"
exe="$(realpath "$1")"; out="$(realpath -m "$2")"
dir="$(mktemp -d)"; mkdir -p "$out"
(cd "$dir" && exec python3 -m http.server 8870 --bind 127.0.0.1 > /dev/null 2>&1) &
srv=$!
sleep 1
xvfb-run -a -s "-screen 0 1920x1080x24" "${GODOT:-godot}" --path "$here" --rendering-driver opengl3 --script res://tools/launcher_shots.gd -- --dir="$dir" --exe="$exe" --out="$out" --dev
kill "$srv" 2> /dev/null
