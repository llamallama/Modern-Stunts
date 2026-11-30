#!/bin/bash
# Chocolate Stunts' 6907 replays against the original's state on every tick
# (game/tools/replay_corpus.gd); usage and env vars in docs/tools.md
set -u
cd "$(dirname "$0")/.."
MAIN="$(cd "$(git rev-parse --git-common-dir)/.." && pwd)"
DATA="${STUNTS_DIR:-$HOME/Downloads/stunts}"
IMAGE=localhost/stunts-godot
ORACLES="$MAIN/scratch/oracles"
RPLS="$MAIN/scratch/chocolate/repo/tools/scripts/rpls_golden/replays.zip"
OUT=scratch/replay_corpus
source tools/headroom.sh  # LOAD_MAX, wait_slot
JOBS=${JOBS:-$LOAD_MAX}
SHARDS=$(( JOBS * 4 ))  # short shards, so a busy system holds back the next ones
[ -f "$RPLS" ] || { echo "missing $RPLS (the Chocolate clone)"; exit 2; }
[ -d game/bin ] || echo "warning: no game/bin (the native library): about 15 times slower"
mkdir -p "$ORACLES" "$OUT"
if [ ! -f "$ORACLES/BINs.zip" ]; then
  echo "downloading BINs.zip (1.35 GB)"
  curl --fail -L -sS --retry 3 -o "$ORACLES/BINs.zip.part" \
    https://github.com/CommonLoon102/restunts4d-oracles/releases/download/v1.0.5/BINs.zip || exit 2
  mv "$ORACLES/BINs.zip.part" "$ORACLES/BINs.zip"
fi
if [ ! -d "$ORACLES/cars" ]; then
  mkdir -p "$ORACLES/cars.part"
  for d in "$MAIN/cars" "$MAIN/scratch/chocolate/repo/tools/scripts/cars" "$MAIN/scratch/chocolate/repo/assets/cars"; do
    [ -d "$d" ] || continue
    find "$d" -type f | while read -r f; do
      b=$(basename "$f" | tr a-z A-Z)
      [ -e "$ORACLES/cars.part/$b" ] || cp "$f" "$ORACLES/cars.part/$b"
    done
  done
  mv "$ORACLES/cars.part" "$ORACLES/cars"
fi
rm -f "$OUT"/shard_*.txt
mkdir -p cars  # mount point (git-ignored) for the custom car folder res://../cars
CONTAINER="stunts-corpus-$$"
podman build -q -t "$IMAGE" export > /dev/null || exit 2
podman run -d --rm --name "$CONTAINER" -e STUNTS_DIR=/data/ -v "$DATA":/data:Z -v "$PWD":/work:Z \
  -v "$ORACLES":/oracles:Z -v "$ORACLES/cars":/work/cars:Z -v "$RPLS":/rpls.zip:ro,Z -w /work/game "$IMAGE" \
  sleep infinity > /dev/null
trap 'podman stop -t 0 "$CONTAINER" > /dev/null 2>&1' EXIT
podman exec "$CONTAINER" godot --headless --import > /dev/null 2>&1
TOTAL=${COUNT:-6907}
[ "$TOTAL" -gt 6907 ] && TOTAL=6907
[ -n "${NAMES:-}" ] && TOTAL=$(echo "$NAMES" | tr , '\n' | wc -l)
START=$(date +%s)
(
  for k in $(seq 0 $((SHARDS - 1))); do
    wait_slot
    podman exec -e RPLS=/rpls.zip -e BINS=/oracles/BINs.zip -e SHARD=$k -e SHARDS=$SHARDS \
      -e COUNT="${COUNT:-}" -e NAMES="${NAMES:-}" -e PLUGINS="${PLUGINS:-}" "$CONTAINER" \
      godot --headless --script res://tools/replay_corpus.gd > "$OUT/shard_$k.txt" 2>&1 &
  done
  wait
) &
lines() { cat "$OUT"/shard_*.txt 2>/dev/null | grep -E "^[^ ]+ (ok|DIFFERS|skipped)"; }
progress() {
  local all ok differ skip
  all=$(lines)
  ok=$(grep -c " ok:" <<< "$all"); differ=$(grep -c " DIFFERS:" <<< "$all"); skip=$(grep -c " skipped:" <<< "$all")
  echo "$(( $(date +%s) - START )) s: $((ok + differ + skip)) of $TOTAL done, $ok ok, $differ differ, $skip skipped"
}
while [ -n "$(jobs -rp)" ]; do sleep 10; progress; done
wait
lines | grep " DIFFERS:" | sort > "$OUT/differs.txt"
lines | grep " skipped:" | sort > "$OUT/skipped.txt"
if grep -l "Parse Error" "$OUT"/shard_*.txt; then echo "parse errors, see the files above"; exit 2; fi
# a script error belongs to the replay line that follows it
for f in "$OUT"/shard_*.txt; do
  awk '/SCRIPT ERROR/ { n++; if (!e) e = $0; next }
       /^[^ ]+ (ok|DIFFERS|skipped)/ { if (n) print $1 " " n " script errors, the first: " e; n = 0; e = "" }' "$f"
done | sort > "$OUT/errors.txt"
progress
echo "$(wc -l < "$OUT/errors.txt") with script errors; in $OUT/: differs.txt, skipped.txt, errors.txt, shard_*.txt"
done_ok=$(lines | grep -c " ok:")
[ ! -s "$OUT/differs.txt" ] && [ ! -s "$OUT/errors.txt" ] && [ "$done_ok" -eq "$TOTAL" ]
