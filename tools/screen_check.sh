#!/bin/bash
# Screen check: drives a build through the title pictures, the 3D intro and a few menus (--input-script,
# --fixed-fps 20, on its own Xvfb display at 1920x1440) and saves the window's real picture (the viewport's
# texture, not MenuScreen's pixels) at each step; fails when two pictures in a row that must differ are the
# same file, as when MenuScreen.refresh kept a shared copy of its pixels and the screen froze on its first
# picture. Steps (frame time): the "prod" picture, the "titl" picture, three moments of the 3D intro,
# Enter to the main menu, the pointer on its Option button, a click into the Options menu, Escape back.
# Usage: tools/screen_check.sh BUILD [OUTDIR] (default scratch/screen_check); STUNTS_DIR as for the game.
# One game window, leaving HEADROOM threads free (tools/headroom.sh).
set -u
cd "$(dirname "$0")/.."
BIN=$1
OUT=${2:-scratch/screen_check}
DATA="${STUNTS_DIR:-$HOME/Downloads/stunts}"
source tools/headroom.sh  # LOAD_MAX, cap_game_threads
JOBS=1
cap_game_threads
SIZE=1920x1440
rm -rf "$OUT"
mkdir -p "$OUT"
OUT=$(cd "$OUT" && pwd)

# step name|commands before its picture
STEPS=(
  "01_prod|wait 2500"
  "02_titl|wait 5000"
  "03_intro|wait 5000"
  "04_intro|wait 500"
  "05_intro|wait 500"
  "06_menu|key Enter;wait 2500"
  "07_menu_option|mouse 283 140;wait 500"
  "08_options|click 283 140;wait 2500"
  "09_menu_back|key Escape;wait 2500"
)
CMDS="$OUT/commands.txt"
: > "$CMDS"
for s in "${STEPS[@]}"; do
  IFS=';' read -ra cmds <<< "${s#*|}"
  printf '%s\n' "${cmds[@]}" >> "$CMDS"
  echo "shot $OUT/${s%%|*}.png" >> "$CMDS"
done
echo quit >> "$CMDS"

fifo=$(mktemp -u)
mkfifo "$fifo"
Xvfb -displayfd 3 -screen 0 "${SIZE}x24" -nolisten tcp -noreset 3> "$fifo" > /dev/null 2>&1 &
XPID=$!
read -r d < "$fifo"
rm -f "$fifo"
trap 'kill $XPID 2> /dev/null' EXIT
DISPLAY=":$d" WAYLAND_DISPLAY= timeout 300 "$BIN" --windowed --resolution "$SIZE" --fixed-fps 20 -- \
  --data-dir="$DATA" --window="$SIZE" --input-script="$CMDS" > "$OUT/log.txt" 2>&1
code=$?

bad=0
[ $code -ne 0 ] && { echo "FAIL the game exited with $code (see $OUT/log.txt)"; bad=1; }
prev=""
for s in "${STEPS[@]}"; do
  name=${s%%|*}
  if [ ! -s "$OUT/$name.png" ]; then
    echo "FAIL $name: no picture"
    bad=1
  elif [ -n "$prev" ] && cmp -s "$OUT/$prev.png" "$OUT/$name.png"; then
    echo "FAIL $name: the same picture as $prev"
    bad=1
  fi
  prev=$name
done
[ $bad -eq 0 ] && echo "PASS: ${#STEPS[@]} pictures, each different from the one before (in $OUT/)"
exit $bad
