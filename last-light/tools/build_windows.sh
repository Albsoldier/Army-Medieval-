#!/usr/bin/env bash
# Builds the Windows desktop app: last-light/build/windows/LastLight.exe and
# LastLight.pck (the game data, which LastLight.exe loads from beside itself)
# (WINDOWS_DESKTOP_EXPORT_REPORT.md). Runs on Linux, macOS or Windows (Git Bash).
#
#   LAST_LIGHT_API_URL=https://<worker host> GODOT=/path/to/godot tools/build_windows.sh [release|debug]
#
# LAST_LIGHT_API_URL: the island server the app talks to (the same value as the
#   repository variable CI uses for the web build). Written into project.godot
#   only for the export and put back afterwards, so it is never committed. Without
#   it the app is built offline-only (single player, no accounts or multiplayer).
# GODOT: the Godot 4.4.1 editor binary (default: "godot" on the PATH), with the
#   4.4.1 export templates installed (they include windows_release_x86_64.exe).
set -euo pipefail

mode="${1:-release}"
here="$(cd "$(dirname "$0")/.." && pwd)"          # last-light/
game="$here/game"
out="$here/build/windows"
godot="${GODOT:-godot}"
url="${LAST_LIGHT_API_URL:-}"

if [[ -n "$url" && "$url" != https://* ]]; then
  echo "LAST_LIGHT_API_URL must start with https://" >&2
  exit 1
fi

mkdir -p "$out"
cp "$game/project.godot" "$out/.project.godot.bak"
restore() { cp "$out/.project.godot.bak" "$game/project.godot"; rm -f "$out/.project.godot.bak"; }
trap restore EXIT

if [[ -n "$url" ]]; then
  sed -i.tmp "s|^api/base_url=.*|api/base_url=\"${url%/}\"|" "$game/project.godot" && rm -f "$game/project.godot.tmp"
  echo "Server: set for this build"
else
  echo "Server: none (an offline build)"
fi

"$godot" --headless --path "$game" --import > /dev/null 2>&1 || true
"$godot" --headless --path "$game" "--export-$mode" "Windows Desktop" "$out/LastLight.exe"
test -f "$out/LastLight.exe"
test -f "$out/LastLight.pck"

# The icon and version details ("Last Light", the project version) in the .exe.
# Godot sets them during the export when its editor settings point at rcedit (on
# Linux and macOS, run through Wine). Otherwise, with Node.js and the "resedit"
# package, tools/set_exe_resources.cjs does it here.
version="$(sed -n 's/^config\/version="\(.*\)"/\1/p' "$game/project.godot" | head -1)"
if command -v node > /dev/null && node -e "require('resedit'); require('pe-library')" 2> /dev/null; then
  node "$here/tools/set_exe_resources.cjs" "$out/LastLight.exe" "$game/icon.ico" "${version:-0.1.0}"
else
  echo "Note: node + resedit not found; the .exe keeps whatever icon and details the export gave it."
fi
ls -l "$out"
echo "Built $out/LastLight.exe and LastLight.pck ($mode). Ship both files, in the same folder."
