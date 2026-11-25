#!/bin/bash
# "Inspection time": eight views of each of 20 random cars, opened in Loupe;
# usage and env vars in docs/tools.md
set -u
cd "$(dirname "$0")/.."
DATA="${STUNTS_DIR:-$HOME/Downloads/stunts}"
OUT=${INSPECTION_OUT:-scratch/inspection}
BIN=${INSPECTION_BIN:-./build/linux/stunts}  # another build, for before/after comparisons
mkdir -p "$OUT"
# Default: COUNT (20) cars with every type (packed, game 3SH, cars/ 3SH, all
# H3D), the rest random; ALL=1 every car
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
    IDS=$( { echo "$ALWAYS"; echo "$H3D"; echo "$ORIG" | shuf -n 4; echo "$GAME3" | shuf -n 4; echo "$CUSTOM3" | shuf -n 4; } | grep . | sort -u)
    FILL=$((N - $(echo "$IDS" | wc -l)))
    [ $FILL -gt 0 ] && IDS=$( { echo "$IDS"; echo "$ALLIDS" | grep -vxF -f <(echo "$IDS") | shuf -n $FILL; } | sort -u)
  fi
fi
VIEWS=(front_right_45 front_left_45 rear_right_45 rear_left_45 front_right_28 front_left_28 rear_right_28 rear_left_28)
source tools/headroom.sh  # LOAD_MAX, wait_slot
JOBS=${JOBS:-$(( NPROC / 2 < LOAD_MAX ? NPROC / 2 : LOAD_MAX ))}
cap_game_threads
render() {  # the gallery's eight views of car $1
  local id=$1
  rm -rf "$OUT/g_$id"
  GALLERY_VIEWS=$(IFS=,; echo "${VIEWS[*]}") GALLERY_ONLY=$id timeout 120 "$BIN" -- --data-dir="$DATA" ${INSPECTION_FLAGS:-} --gallery="$OUT/g_$id" --track=tracks/gallery_empty.trk > "$OUT/log_$id.txt" 2>&1
}
size_ok() {  # every view of car $1 is 1280x720 (gallery.gd SIZE; busy runs miss it)
  local v
  for v in "${VIEWS[@]}"; do
    file "$OUT/g_$1/cars/$1/straight_$v.png" 2>/dev/null | grep -q "1280 x 720" || return 1
  done
}
TODO=$IDS
for attempt in 1 2 3 4 5 6; do  # each retry with half as many windows at once, the last three one at a time
  [ $attempt -gt 1 ] && JOBS=$(( JOBS > 2 ? JOBS / 2 : 1 ))
  [ $attempt -ge 4 ] && JOBS=1
  cap_game_threads
  for id in $TODO; do wait_slot; render "$id" & done
  wait
  RETRY=""
  for id in $TODO; do size_ok "$id" || RETRY="$RETRY $id"; done
  TODO=$RETRY
  [ -z "$TODO" ] && break
  echo "wrong size or missing, rendering again:$TODO"
done
SETTLE=0
JOBS=$LOAD_MAX
FILES=()
for id in $IDS; do
  d="$OUT/g_$id/cars/$id"
  size_ok "$id" || { echo "no pictures for $id"; continue; }
  inputs=()
  for v in "${VIEWS[@]}"; do inputs+=(-threads 1 -i "$d/straight_$v.png"); done
  wait_slot
  ffmpeg -loglevel error -y -filter_complex_threads 1 "${inputs[@]}" \
    -filter_complex "[0][1]hstack[a];[2][3]hstack[b];[4][5]hstack[c];[6][7]hstack[d];[a][b]hstack[r1];[c][d]hstack[r2];[r1][r2]vstack,drawtext=text=$id:x=10:y=10:fontcolor=yellow:fontsize=40" \
    -threads 1 "$OUT/$id.png" &
  FILES+=("$OUT/$id.png")
done
wait
echo "${FILES[@]}"
[ "${INSPECTION_NO_VIEW:-0}" = 1 ] || setsid loupe "${FILES[@]}" > /dev/null 2>&1 &
