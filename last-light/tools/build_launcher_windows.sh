#!/usr/bin/env bash
# Builds the Windows launcher: build/launcher/LastLightLauncher.exe and
# LastLightLauncher.pck (LAST_LIGHT_LAUNCHER_STEP1_REPORT.md).
#   GODOT=/path/to/godot tools/build_launcher_windows.sh [release|debug]
# LAST_LIGHT_MANIFEST_URL (optional, HTTPS) and LAST_LIGHT_DOWNLOAD_HOSTS (optional,
# comma-separated) are written into launcher/project.godot for the export only and
# put back afterwards. Without them the launcher says the update server isn't set up.
set -euo pipefail
mode="${1:-release}"
here="$(cd "$(dirname "$0")/.." && pwd)"
proj="$here/launcher"
out="$here/build/launcher"
godot="${GODOT:-godot}"
url="${LAST_LIGHT_MANIFEST_URL:-}"
hosts="${LAST_LIGHT_DOWNLOAD_HOSTS:-}"
[[ -n "$url" && "$url" != https://* ]] && { echo "LAST_LIGHT_MANIFEST_URL must start with https://" >&2; exit 1; }
# Production signing (LAST_LIGHT_PRODUCTION_RELEASE_GUIDE.md): a release build only
# trusts the public key(s) in launcher/keys/. Without one it can't install updates.
if [[ "$mode" == release ]]; then
  if [[ ! -f "$proj/keys/manifest_public.pem" ]]; then
    echo "WARNING: launcher/keys/manifest_public.pem is missing: this release launcher will refuse every update." >&2
  elif command -v node > /dev/null; then
    node "$here/tools/release/release.mjs" keyinfo --public "$proj/keys/manifest_public.pem" | grep -E '"(key_id|bits)"'
  fi
  if grep -rlE -- "-----BEGIN (RSA |EC |ENCRYPTED )?PRIVATE KEY-----" "$proj" > /dev/null 2>&1; then
    echo "A PRIVATE key is inside launcher/. Remove it before building." >&2; exit 1
  fi
fi
mkdir -p "$out"
cp "$proj/project.godot" "$out/.project.godot.bak"
restore() { cp "$out/.project.godot.bak" "$proj/project.godot"; rm -f "$out/.project.godot.bak"; }
trap restore EXIT
if [[ -n "$url" ]]; then
  sed -i.tmp "s|^manifest_url=.*|manifest_url=\"$url\"|" "$proj/project.godot"; rm -f "$proj/project.godot.tmp"
fi
if [[ -n "$hosts" ]]; then
  list="$(echo "$hosts" | sed 's/[[:space:]]//g; s/,/", "/g')"
  sed -i.tmp "s|^allowed_hosts=.*|allowed_hosts=PackedStringArray(\"$list\")|" "$proj/project.godot"; rm -f "$proj/project.godot.tmp"
fi
"$godot" --headless --path "$proj" --import > /dev/null 2>&1 || true
"$godot" --headless --path "$proj" "--export-$mode" "Windows Desktop" "$out/LastLightLauncher.exe"
test -f "$out/LastLightLauncher.exe" && test -f "$out/LastLightLauncher.pck"
version="$(sed -n 's/^config\/version="\(.*\)"/\1/p' "$proj/project.godot" | head -1)"
if command -v node > /dev/null && node -e "require('resedit'); require('pe-library')" 2> /dev/null; then
  node "$here/tools/set_exe_resources.cjs" "$out/LastLightLauncher.exe" "$proj/icon.ico" "${version:-0.1.0}" "Last Light Launcher" LastLightLauncher
fi
ls -l "$out"
echo "Built $out/LastLightLauncher.exe and LastLightLauncher.pck ($mode). Put them beside LastLight.exe, or choose the game folder in its Settings."
