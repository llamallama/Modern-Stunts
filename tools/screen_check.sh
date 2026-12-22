#!/bin/bash
# Screen check (BUILD [OUTDIR]): fails when the window's real picture stays
# the same between steps through the title, intro and menus (docs/tools.md)
set -u
cd "$(dirname "$0")/.."
BIN=$1
OUT=${2:-scratch/screen_check}
DATA="${STUNTS_DIR:-$HOME/Downloads/stunts}"
source tools/headroom.sh  # LOAD_MAX, cap_game_threads
source tools/xvfb.sh  # xvfb SIZE
JOBS=1
cap_game_threads
SIZE=1920x1440
mkdir -p "$OUT"
OUT=$(cd "$OUT" && pwd)

# step name|commands before its picture; `screen` and `changed` wait, with
# a timeout (docs/flags.md)
STEPS=(
  "01_prod|screen prod"
  "02_titl|screen titl"
  "03_intro|screen intro"
  "04_intro|changed"
  "05_intro|changed"
  "06_menu|key Enter;screen main_menu"
  "07_menu_option|mouse 283 140;changed"
  "08_options|click 283 140;screen options"
  "09_menu_back|key Escape;screen main_menu"
)
# no picture of an earlier run may stand in for this run's; logs are rewritten
for s in "${STEPS[@]}"; do rm -f "$OUT/${s%%|*}.png"; done
CMDS="$OUT/commands.txt"
: > "$CMDS"
for s in "${STEPS[@]}"; do
  IFS=';' read -ra cmds <<< "${s#*|}"
  printf '%s\n' "${cmds[@]}" >> "$CMDS"
  echo "shot $OUT/${s%%|*}.png" >> "$CMDS"
done
echo quit >> "$CMDS"

xvfb "$SIZE" || exit 1
trap 'kill $XPID 2> /dev/null' EXIT
game() {  # COMMANDS LOG: the game on this display, driven by a command file
  timeout 300 "$BIN" --display-driver x11 --audio-driver Dummy --windowed --resolution "$SIZE" --fixed-fps 20 -- \
    --data-dir="$DATA" --window="$SIZE" --input-script="$1" > "$2" 2>&1
}
game "$CMDS" "$OUT/log.txt"
code=$?

bad=0
[ $code -ne 0 ] && { echo "FAIL the game exited with $code (see $OUT/log.txt)"; bad=1; }
grep -q "SCRIPT ERROR" "$OUT/log.txt" && { echo "FAIL script errors in $OUT/log.txt"; bad=1; }
# closed as the window's close button does, on each screen: no script errors
CLOSES=(
  "intro|screen intro"
  "options|screen intro;key Enter;screen main_menu;click 283 140;screen options"
  "replay_menu|screen intro;key Enter;screen main_menu;click 160 165;screen race;key Escape;screen replay"
)
for c in "${CLOSES[@]}"; do
  name=${c%%|*}
  echo "${c#*|}" | tr ';' '\n' > "$OUT/close_$name.txt"
  echo close >> "$OUT/close_$name.txt"
  game "$OUT/close_$name.txt" "$OUT/close_$name.log" || { echo "FAIL closed on $name: the game exited with $? (see $OUT/close_$name.log)"; bad=1; }
  grep -q "SCRIPT ERROR" "$OUT/close_$name.log" && { echo "FAIL closed on $name: script errors in $OUT/close_$name.log"; bad=1; }
done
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
[ $bad -eq 0 ] && echo "PASS: ${#STEPS[@]} pictures, each different from the one before, and ${#CLOSES[@]} closes with no script errors (in $OUT/)"
exit $bad
