#!/usr/bin/env bash
# Production-signing tests for the launcher (LAST_LIGHT_PRODUCTION_RELEASE_GUIDE.md):
# makes disposable keys and signed manifests with the real release tool in a scratch
# folder, serves them on 127.0.0.1:8872, runs tools/signing_test.gd, then deletes
# the scratch folder (keys included).
#   GODOT=/path/to/godot launcher/tools/run_signing_test.sh
set -uo pipefail
here="$(cd "$(dirname "$0")/.." && pwd)"
dir="$(mktemp -d)"
trap 'kill "${srv:-0}" 2> /dev/null; rm -rf "$dir"' EXIT
node "$here/tools/make_signing_fixtures.mjs" "$dir" || exit 1
(cd "$dir" && exec python3 -m http.server 8872 --bind 127.0.0.1 > /dev/null 2>&1) &
srv=$!
sleep 1
"${GODOT:-godot}" --headless --path "$here" --script res://tools/signing_test.gd -- --dir="$dir"
