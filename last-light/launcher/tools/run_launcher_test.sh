#!/usr/bin/env bash
# Runs launcher/tools/launcher_test.gd with a local web server for its manifests.
#   GODOT=/path/to/godot launcher/tools/run_launcher_test.sh <path to a LastLight.exe> [out dir]
set -uo pipefail
here="$(cd "$(dirname "$0")/.." && pwd)"
exe="$(realpath "${1:?a LastLight.exe (build/windows/LastLight.exe)}")"
dir="${2:-$(mktemp -d)}"
mkdir -p "$dir"
(cd "$dir" && exec python3 -m http.server 8870 --bind 127.0.0.1 > /dev/null 2>&1) &
srv=$!
sleep 1
"${GODOT:-godot}" --headless --path "$here" --script res://tools/launcher_test.gd -- --dir="$dir" --exe="$exe" --dev
code=$?
kill "$srv" 2> /dev/null
exit $code
