#!/bin/bash
# Replay corpus check: Chocolate Stunts' 6907 replays against the original's own state on every tick
# (game/tools/replay_corpus.gd). Usage: [COUNT=N] [NAMES=0001,0002] [JOBS=N] [PLUGINS=path|all|id,id]
# tools/replay_corpus.sh (PLUGINS: the race through the plugin path or with the game's own plugins on)
# JOBS replays shards at once (default LOAD_MAX), leaving HEADROOM threads free (tools/headroom.sh).
# Needs the Chocolate clone (scratch/chocolate/repo, its replays.zip and car packs) and the dumps, BINs.zip of
# github.com/CommonLoon102/restunts4d-oracles v1.0.5 (1.35 GB, downloaded into scratch/oracles/ when missing),
# both under the main checkout's scratch/. Cars: the game folder's, the project's cars/ and Chocolate's
# packs, copied once with upper-case names into scratch/oracles/cars/.
# Progress: one line every 10 s here; each replay's line in scratch/replay_corpus/shard_*.txt as it ends
# (tail -f scratch/replay_corpus/shard_*.txt). At the end: differs.txt, skipped.txt, errors.txt (replays during
# which the port logged script errors) and the counts.
set -u
cd "$(dirname "$0")/.."
MAIN="$(cd "$(git rev-parse --git-common-dir)/.." && pwd)"
DATA="${STUNTS_DIR:-$HOME/Downloads/stunts}"
IMAGE=docker.io/barichello/godot-ci:4.7.2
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
podman run -d --rm --name "$CONTAINER" -e STUNTS_DIR=/data/ -v "$DATA":/data:Z -v "$PWD":/work:Z \
  -v "$ORACLES":/oracles:Z -v "$ORACLES/cars":/work/cars:Z -v "$RPLS":/rpls.zip:ro,Z -w /work/game "$IMAGE" \
  sleep infinity > /dev/null
trap 'podman stop -t 0 "$CONTAINER" > /dev/null 2>&1' EXIT
podman exec "$CONTAINER" godot --headless --import > /dev/null 2>&1
TOTAL=${COUNT:-6907}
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
# script errors (the port's own, while a replay ran) belong to the replay line that follows them
for f in "$OUT"/shard_*.txt; do
  awk '/SCRIPT ERROR/ { n++; if (!e) e = $0; next }
       /^[^ ]+ (ok|DIFFERS|skipped)/ { if (n) print $1 " " n " script errors, the first: " e; n = 0; e = "" }' "$f"
done | sort > "$OUT/errors.txt"
progress
echo "$(wc -l < "$OUT/errors.txt") with script errors; in $OUT/: differs.txt, skipped.txt, errors.txt, shard_*.txt"
[ ! -s "$OUT/differs.txt" ]
