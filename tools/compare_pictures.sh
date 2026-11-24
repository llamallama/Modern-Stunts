#!/bin/bash
# compare_pictures.sh A B: every .png under A against the same path under B,
# pixel by pixel; prints MISSING / SIZE / DIFF lines, exits 1 if any differ
A=$1; B=$2
SETTLE=${SETTLE:-0}  # each job is one short single-thread ffmpeg pair
source "$(dirname "$0")/headroom.sh"  # LOAD_MAX, wait_slot
JOBS=${JOBS:-$LOAD_MAX}
OUT=$(mktemp)
one() {  # N FILE: "N line" in OUT if FILE differs from its twin under B
  local f=$2 g="$B/${2#$A/}" sa sb ma mb
  if [ ! -f "$g" ]; then echo "$1 MISSING $g"; return; fi
  cmp -s "$f" "$g" && return
  sa=$(file "$f" | grep -o '[0-9]* x [0-9]*'); sb=$(file "$g" | grep -o '[0-9]* x [0-9]*')
  if [ "$sa" != "$sb" ]; then echo "$1 SIZE $f $sa vs $sb"; return; fi
  ma=$(ffmpeg -loglevel error -threads 1 -i "$f" -pix_fmt rgba -f md5 - 2>/dev/null)
  mb=$(ffmpeg -loglevel error -threads 1 -i "$g" -pix_fmt rgba -f md5 - 2>/dev/null)
  [ -n "$ma" ] && [ "$ma" = "$mb" ] || echo "$1 DIFF $f"
}
mapfile -t FILES < <(find "$A" -name '*.png' | sort)
n=${#FILES[@]}
[ "$n" -gt 0 ] || { echo "no pictures under $A"; exit 2; }
SHARDS=$(( JOBS * 4 ))  # short shards, so a busy system holds back the next ones
shard() {  # S: every SHARDS-th picture from S
  for (( i = $1; i < n; i += SHARDS )); do one $(( i + 1 )) "${FILES[i]}"; done >> "$OUT"
}
for (( s = 0; s < SHARDS && s < n; s++ )); do wait_slot; shard "$s" & done
wait
sort -n "$OUT" | cut -d' ' -f2-; bad=$(wc -l < "$OUT"); rm -f "$OUT"
echo "$n compared, $bad different"
[ "$bad" -eq 0 ]
