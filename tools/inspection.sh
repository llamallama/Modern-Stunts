#!/bin/bash
# "Inspection time": one picture per car with eight views of it, all cars (the original game's and the
# ones in cars/), then every picture opened in one Loupe window (arrow keys flip between cars).
# Top row: front-right, front-left, rear-right, rear-left at 45 degrees; bottom row: the same four at 28
# degrees off the nose or tail. Camera 15 degrees up, 1.45 bounding radii away (game/gallery.gd VIEWS).
# With car ids as arguments only those cars. Pictures: scratch/inspection/<ID>.png. STUNTS_DIR defaults to ~/Downloads/stunts. Run from the project root.
set -u
cd "$(dirname "$0")/.."
DATA="${STUNTS_DIR:-$HOME/Downloads/stunts}"
OUT=scratch/inspection
mkdir -p "$OUT"
if [ $# -gt 0 ]; then IDS="$*"; else rm -rf "$OUT"; mkdir -p "$OUT"; IDS=$( { ls "$DATA" | sed -n 's/^CAR\(.*\)\.RES$/\1/p'; ls cars 2>/dev/null | sed -n 's/^CAR\(.*\)\.RES$/\1/p'; } | sort -u); fi
FILES=()
for id in $IDS; do
  GALLERY_VIEWS=front_right_45,front_left_45,rear_right_45,rear_left_45,front_right_28,front_left_28,rear_right_28,rear_left_28 GALLERY_ONLY=$id timeout 120 ./build/linux/stunts -- --data-dir="$DATA" --gallery="$OUT/g_$id" --track=tracks/gallery_empty.trk > "$OUT/log_$id.txt" 2>&1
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
setsid loupe "${FILES[@]}" > /dev/null 2>&1 &
