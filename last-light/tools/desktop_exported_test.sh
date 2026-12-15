#!/usr/bin/env bash
# Windows desktop export (WINDOWS_DESKTOP_EXPORT_REPORT.md): runs the EXPORTED game
# data (build/windows/LastLight.pck, made by tools/build_windows.sh) in a real
# window on a virtual X display, with the Linux build of the same Godot 4.4.1
# engine (the .exe itself needs Windows, or a working Wine), and drives it from
# outside as a user would:
#   1. it starts and, given a local room server, makes and joins a room;
#   2. the window is resized (as by dragging its edge) and the picture follows;
#   3. no script errors in its log.
# Screenshots of the window at each step. Full screen and closing the window are
# not driven from outside here: a bare X display has no window manager, so it
# carries out neither (an empty Godot project ignores them too). They are tested
# inside the game by game/tools/desktop_test.gd.
#   GODOT=/path/to/godot tools/desktop_exported_test.sh <out dir> [-- game args]
# Needs: Xvfb, xdotool, ImageMagick (import).
set -uo pipefail
here="$(cd "$(dirname "$0")/.." && pwd)"
out="${1:?out dir}"; shift
[[ "${1:-}" == "--" ]] && shift
godot="${GODOT:-godot}"
pck="${PCK:-$here/build/windows/LastLight.pck}"   # (PCK=...: a copy elsewhere)
mkdir -p "$out"
disp=":57"
Xvfb "$disp" -screen 0 1920x1080x24 > /dev/null 2>&1 &
xpid=$!
sleep 2
export DISPLAY="$disp"
result() { echo "EXPORTED_TEST $1 $2 ${3:-}" | tee -a "$out/result.txt"; }
: > "$out/result.txt"

"$godot" --main-pack "$pck" --rendering-driver opengl3 -- "$@" > "$out/game.log" 2>&1 &
gpid=$!
win=""
for i in $(seq 1 120); do
  win="$(xdotool search --pid "$gpid" 2> /dev/null | tail -1)"
  [[ -n "$win" ]] && grep -q "NET_JOINED\|Room " "$out/game.log" 2> /dev/null && break
  sleep 1
done
sleep 20
import -window "$win" "$out/1_started.png"
geo="$(xdotool getwindowgeometry "$win" 2> /dev/null | grep Geometry | awk '{print $2}')"
result started "$([[ -n "$win" ]] && echo PASS || echo FAIL)" "window $win geometry $geo"
if grep -q "NET_JOINED" "$out/game.log"; then result room_joined PASS "$(grep -m1 NET_JOINED "$out/game.log")"; fi

xdotool windowsize "$win" 1000 750
sleep 15
geo2="$(xdotool getwindowgeometry "$win" | grep Geometry | awk '{print $2}')"
import -window "$win" "$out/2_resized_1000x750.png"
result resized "$([[ "$geo2" == "1000x750" ]] && echo PASS || echo FAIL)" "geometry now $geo2"

kill "$gpid" 2> /dev/null
errs="$(grep -c "SCRIPT ERROR" "$out/game.log")"
result no_script_errors "$([[ "$errs" == "0" ]] && echo PASS || echo FAIL)" "$errs"
kill "$xpid" 2> /dev/null
grep -q FAIL "$out/result.txt" && exit 1 || exit 0
