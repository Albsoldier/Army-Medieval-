#!/usr/bin/env bash
# Runs the step 2 update tests (tools/update_test.gd) against a local mock update
# server and test packages. Never touches production hosting. The launcher's own
# settings (user://launcher.cfg) are put back afterwards.
#   GODOT=/path/to/godot launcher/tools/run_update_test.sh [work dir]
set -uo pipefail
here="$(cd "$(dirname "$0")/.." && pwd)"
work="$(realpath -m "${1:-$(mktemp -d)}")"
port=8871
rm -rf "$work"; mkdir -p "$work"
python3 "$here/tools/make_test_packages.py" "$work/packages" > /dev/null
python3 "$here/tools/mock_update_server.py" "$work/packages" "$port" &
srv=$!
sleep 1
cfg="$HOME/.local/share/LastLightLauncher/launcher.cfg"
[[ -f "$cfg" ]] && cp "$cfg" "$work/launcher.cfg.before"
"${GODOT:-godot}" --headless --path "$here" --script res://tools/update_test.gd -- --dir="$work/packages" --port=$port --appdata="$work/appdata/LastLight" --dev
code=$?
kill "$srv" 2> /dev/null
[[ -f "$work/launcher.cfg.before" ]] && cp "$work/launcher.cfg.before" "$cfg"
exit $code
