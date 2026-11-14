#!/bin/bash
# menu_check.sh BUILD OUTDIR: each scenario of tools/menu_scripts/*.txt played into the menus with
# --menu-script (MenuScript) and --fixed-fps 10, so two runs of the same build give the same pictures.
# Each scenario gets a fresh copy of the game folder (STUNTS_DIR, default ~/Downloads/stunts) without
# its .HIG files, plus the loops V01ROAD and V02DIRT (8 tracks), and the build runs from a copy in a scratch folder (no cars/ folder: the game
# folder's 16 cars only). Pictures go to OUTDIR/<scenario>/<shot>.png; compare with
# tools/compare_pictures.sh BASELINE OUTDIR. ONLY=regex limits the scenarios.
set -u
cd "$(dirname "$0")/.."
BIN=$1
OUT=$(realpath -m "$2")
DATA="${STUNTS_DIR:-$HOME/Downloads/stunts}"
rm -rf "$OUT"
mkdir -p "$OUT"
bindir=$(mktemp -d)
cp "$BIN" "$bindir/stunts"
for script in tools/menu_scripts/*.txt; do
  [ -e "$script" ] || continue
  name=$(basename "$script" .txt)
  if [ -n "${ONLY:-}" ] && ! [[ $name =~ $ONLY ]]; then continue; fi
  data=$(mktemp -d)
  cp -r "$DATA"/. "$data"/
  rm -f "$data"/*.HIG "$data"/*.hig
  cp tracks/validation/V01ROAD.TRK tracks/validation/V02DIRT.TRK "$data"/  # 8 tracks: the Load Track list scrolls
  timeout 600 "$bindir/stunts" --windowed --resolution 1920x1440 --fixed-fps 10 -- --data-dir="$data" \
    --window=1920x1440 --menu-script="$PWD/$script" --out="$OUT/$name" > "$OUT/log_$name.txt" 2>&1
  echo "$name: exit $? $(ls "$OUT/$name" 2>/dev/null | wc -l) pictures"
  grep -i "script error\|MenuScript" "$OUT/log_$name.txt" | head -3
  rm -rf "$data"
done
rm -rf "$bindir"
