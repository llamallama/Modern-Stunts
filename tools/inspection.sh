#!/bin/bash
# "Inspection time": one picture per car with eight views of it, a random 20 cars (see below; the original game's and the
# ones in cars/), then every picture opened in one Loupe window (arrow keys flip between cars).
# Top row: front-right, front-left, rear-right, rear-left at 45 degrees; bottom row: the same four at 28
# degrees off the nose or tail. Camera 15 degrees up, 1.45 bounding radii away (game/gallery.gd VIEWS).
# With car ids as arguments only those cars. For comparisons: INSPECTION_BIN=<build> INSPECTION_OUT=<dir> INSPECTION_FLAGS=--cloud-random=5 INSPECTION_NO_VIEW=1 (fixed clouds make runs repeatable). Pictures: scratch/inspection/<ID>.png. STUNTS_DIR defaults to ~/Downloads/stunts. Run from the project root.
set -u
cd "$(dirname "$0")/.."
DATA="${STUNTS_DIR:-$HOME/Downloads/stunts}"
OUT=${INSPECTION_OUT:-scratch/inspection}
BIN=${INSPECTION_BIN:-./build/linux/stunts}  # another build, for before/after comparisons
mkdir -p "$OUT"
# Default: a random set of 20 cars that always holds every type: the original game's packed cars (ST<id>.P3S),
# the game folder's 3SH cars, the cars/ folder's 3SH cars (low resolution) and every high resolution H3D car, the
# rest random. ALL=1 runs every car instead. COUNT=N changes the 20.
pick() { # pick N ids from the lines on stdin, random
  shuf -n "$1"
}
if [ $# -gt 0 ]; then IDS="$*"; else
  rm -rf "$OUT"; mkdir -p "$OUT"
  ALLIDS=$( { ls "$DATA" | sed -n 's/^CAR\(.*\)\.RES$/\1/p'; ls cars 2>/dev/null | sed -n 's/^CAR\(.*\)\.RES$/\1/p'; } | sort -u)
  if [ "${ALL:-0}" = 1 ]; then IDS="$ALLIDS"; else
    N=${COUNT:-20}
    ORIG=$(ls "$DATA" | sed -n 's/^ST\(.*\)\.P3S$/\1/p')
    GAME3=$(ls "$DATA" | sed -n 's/^ST\(.*\)\.3SH$/\1/p')
    CUSTOM3=$(ls cars 2>/dev/null | sed -n 's/^ST\(.*\)\.3SH$/\1/p' | grep -vxF -f <(echo "$ORIG"; echo "$GAME3"))
    H3D=$(ls cars 2>/dev/null | sed -n 's/^ST\(.*\)\.H3D$/\1/p')
    # MCMU and TERR (the user's reference cars) are always shown
    ALWAYS=$(echo "$ALLIDS" | grep -xF -e MCMU -e TERR)
    IDS=$( { echo "$ALWAYS"; echo "$H3D"; echo "$ORIG" | pick 4; echo "$GAME3" | pick 4; echo "$CUSTOM3" | pick 4; } | grep . | sort -u)
    FILL=$((N - $(echo "$IDS" | wc -l)))
    [ $FILL -gt 0 ] && IDS=$( { echo "$IDS"; echo "$ALLIDS" | grep -vxF -f <(echo "$IDS") | pick $FILL; } | sort -u)
  fi
fi
FILES=()
for id in $IDS; do
  GALLERY_VIEWS=front_right_45,front_left_45,rear_right_45,rear_left_45,front_right_28,front_left_28,rear_right_28,rear_left_28 GALLERY_ONLY=$id timeout 120 "$BIN" -- --data-dir="$DATA" ${INSPECTION_FLAGS:-} --gallery="$OUT/g_$id" --track=tracks/gallery_empty.trk > "$OUT/log_$id.txt" 2>&1
  d="$OUT/g_$id/cars/$id"
  [ -f "$d/straight_front_right_45.png" ] || { echo "no pictures for $id"; continue; }
  ffmpeg -loglevel error -y \
    -i "$d/straight_front_right_45.png" -i "$d/straight_front_left_45.png" -i "$d/straight_rear_right_45.png" -i "$d/straight_rear_left_45.png" \
    -i "$d/straight_front_right_28.png" -i "$d/straight_front_left_28.png" -i "$d/straight_rear_right_28.png" -i "$d/straight_rear_left_28.png" \
    -filter_complex "[0][1]hstack[a];[2][3]hstack[b];[4][5]hstack[c];[6][7]hstack[d];[a][b]hstack[r1];[c][d]hstack[r2];[r1][r2]vstack,drawtext=text=$id:x=10:y=10:fontcolor=yellow:fontsize=40" \
    "$OUT/$id.png"
  FILES+=("$OUT/$id.png")
done
echo "${FILES[@]}"
[ "${INSPECTION_NO_VIEW:-0}" = 1 ] || setsid loupe "${FILES[@]}" > /dev/null 2>&1 &
