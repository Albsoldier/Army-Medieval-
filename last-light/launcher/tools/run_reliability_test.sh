#!/usr/bin/env bash
# Runs the step 2 reliability tests (tools/reliability_test.gd) on stand-in game files.
# The launcher's own settings (user://launcher.cfg) and journal are put back afterwards.
#   GODOT=/path/to/godot launcher/tools/run_reliability_test.sh [work dir]
set -uo pipefail
here="$(cd "$(dirname "$0")/.." && pwd)"
work="$(realpath -m "${1:-$(mktemp -d)}")"
rm -rf "$work"; mkdir -p "$work"
python3 "$here/tools/make_test_packages.py" "$work/packages" > /dev/null
data="$HOME/.local/share/LastLightLauncher"
[[ -f "$data/launcher.cfg" ]] && cp "$data/launcher.cfg" "$work/launcher.cfg.before"
"${GODOT:-godot}" --headless --path "$here" --script res://tools/reliability_test.gd -- --dir="$work/packages" --work="$work/run"
code=$?
[[ -f "$work/launcher.cfg.before" ]] && cp "$work/launcher.cfg.before" "$data/launcher.cfg"
rm -f "$data/updates/journal.json"
exit $code
