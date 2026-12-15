#!/usr/bin/env bash
# Packs build/windows/ (made by tools/build_windows.sh) into
# build/LastLight-<version>-windows-x86_64.zip: one folder holding LastLight.exe,
# LastLight.pck and a short README.txt (WINDOWS_DESKTOP_BUILD_VERIFICATION.md).
# Needs zip. The archive is reproducible: fixed file times, no extra attributes.
#   tools/package_windows.sh
set -euo pipefail
here="$(cd "$(dirname "$0")/.." && pwd)"
version="$(sed -n 's/^config\/version="\(.*\)"/\1/p' "$here/game/project.godot" | head -1)"
name="LastLight-${version}-windows-x86_64"
cd "$here/build"
test -f windows/LastLight.exe && test -f windows/LastLight.pck
rm -rf "$name" "$name.zip"
mkdir "$name"
cp windows/LastLight.exe windows/LastLight.pck "$name/"
printf '%s\r\n' \
  "Last Light ${version} for Windows 10/11 (64-bit)" "" \
  "To play: open LastLight.exe. Keep LastLight.pck in the same folder; it holds the game." "" \
  "First run: Windows may say \"Windows protected your PC\", because the program is not" \
  "code-signed yet. Choose \"More info\", then \"Run anyway\"." "" \
  "Your saves and settings are kept in %APPDATA%\\LastLight" \
  "(paste that into the File Explorer address bar to open it)." "" \
  "Full screen: F11 or Alt+Enter, or Settings > Graphics > Display." \
  "Quit: Esc > Quit, or close the window (it saves first)." "" \
  "Accounts and cloud saves are the same as in the browser version: log in under" \
  "Account to carry your progress between the browser and this PC." "" \
  "This build has not yet been tested on a Windows PC. Please report what you find." > "$name/README.txt"
touch -d "2026-01-01 00:00:00" "$name" "$name"/*
zip -X -r -9 -q "$name.zip" "$name"
unzip -t -q "$name.zip"
ls -l "$name.zip"
sha256sum "$name.zip"
