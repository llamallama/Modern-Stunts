#!/bin/bash
# [ONLY=regex] tools/run_tests.sh [full]: the headless checks against the
# original's code, in one container; env vars and tests in docs/tools.md
cd "$(dirname "$0")/.."
DATA="${STUNTS_DIR:-$HOME/Downloads/stunts}"
IMAGE=localhost/stunts-godot
OUT=scratch/tests
source tools/headroom.sh  # LOAD_MAX, wait_slot
JOBS=${JOBS:-$LOAD_MAX}
TIME_LIMIT=${TIME_LIMIT:-$([ "${1:-}" = full ] && echo 14400 || echo 1800)}
BUILD_LIMIT=${BUILD_LIMIT:-1800}
IMPORT_LIMIT=${IMPORT_LIMIT:-600}
LIB=game/bin/libstunts_native.linux.x86_64.so
[ -f "$LIB" ] || { echo "missing $LIB: run native/build.sh"; exit 2; }
NEWER=$(find native/src -type f -newer "$LIB" | head -1)
[ -z "$NEWER" ] || { echo "$LIB is older than $NEWER: run native/build.sh"; exit 2; }
mkdir -p "$OUT"
CONTAINER="stunts-tests-$$"
godot_run() {  # name, script, env pairs...
  local name=$1 script=$2; shift 2
  local envs=()
  for e in "$@"; do envs+=(-e "$e"); done
  podman exec "${envs[@]}" "$CONTAINER" timeout -k 10 "$TIME_LIMIT" godot --headless --script "res://tools/$script" > "$OUT/$name.txt" 2>&1
  local code=$?
  local last
  last=$(grep -v "ObjectDB\|cleanup\|resources still\|clear (\|PagedAllocator\|^$" "$OUT/$name.txt" | tail -1 | cut -c1-200)
  [ $code -eq 124 ] || [ $code -eq 137 ] && last="over the ${TIME_LIMIT}s time limit"
  if [ $code -eq 0 ] && ! grep -q "SCRIPT ERROR\|Parse Error" "$OUT/$name.txt"; then echo "PASS $name: $last"; else echo "FAIL $name: $last"; fi | tee -a "$OUT/results.log"
}
job() {  # godot_run in the background once a slot is free (only the names ONLY matches)
  if [ -n "${ONLY:-}" ] && ! [[ $1 =~ $ONLY ]]; then return; fi
  wait_slot
  godot_run "$@" &
}
: > "$OUT/results.log"
MAIN="$(cd "$(git rev-parse --git-common-dir)/.." && pwd)"
RPLS="$MAIN/scratch/chocolate/repo/tools/scripts/rpls_golden/replays.zip"
CORPUS=()
if [ -f "$RPLS" ] && [ -f "$MAIN/scratch/oracles/BINs.zip" ]; then
  CORPUS=(-v "$MAIN/scratch/oracles":/oracles:Z -v "$RPLS":/rpls.zip:ro,Z)
fi
timeout -k 10 "$BUILD_LIMIT" podman build -q -t "$IMAGE" export > /dev/null \
  || { echo "podman build failed or ran over ${BUILD_LIMIT} s"; exit 2; }
podman run -d --rm --name "$CONTAINER" -e STUNTS_DIR=/data/ -v "$DATA":/data:Z -v "$PWD":/work:Z "${CORPUS[@]}" \
  -w /work/game "$IMAGE" sleep infinity > /dev/null
trap 'podman stop -t 0 "$CONTAINER" > /dev/null 2>&1' EXIT
podman exec "$CONTAINER" timeout -k 10 "$IMPORT_LIMIT" godot --headless --import \
  > "$OUT/import.txt" 2>&1 || { echo "the import failed or ran over ${IMPORT_LIMIT} s: $OUT/import.txt"; exit 2; }
job check_tracks check_tracks.gd
job vm test_vm.gd
job vm_native test_vm.gd VM=native
job camera test_camera_diff.gd
job guide_default test_guide_diff.gd
job guide_v01 test_guide_diff.gd TRACK=validation/V01ROAD.TRK "NEED=arrow left,arrow right,wrong way,penalty,show penalty,crossing,finish,45b=1,45b=2"
job physics_default test_physics_diff.gd "NEED=moved,stale angle"
job physics_extra test_physics_diff.gd EXTRA=1 "NEED=moved,crash,five passes,stale angle"
job physics_elements test_physics_diff.gd ELEMENTS=85,52,36,34 LANES=0,-150,150 NEED=moved,crash
job physics_opponent test_physics_diff.gd OPP=1 TICKS=600 NEED=moved,contact
job opponent_intro test_opponent_diff.gd MODE=intro TICKS=460 "NEED=new piece,lap,braking,shift"
job leaks test_leaks.gd
job plugins test_plugins.gd
job core test_core.gd
job shipped_plugins test_shipped_plugins.gd
job core_names check_core_names.gd
job frame_waits check_frame_waits.gd
job bad_files test_bad_files.gd
job attacks test_attacks.gd
job pack test_pack.gd
job aero test_aero.gd
job scripts check_scripts.gd
if [ ${#CORPUS[@]} -gt 0 ]; then
  job replay_corpus replay_corpus.gd COUNT=5 RPLS=/rpls.zip BINS=/oracles/BINs.zip
elif [ -z "${ONLY:-}" ] || [[ replay_corpus =~ $ONLY ]]; then
  echo "SKIP replay_corpus: no replays.zip or BINs.zip; tools/replay_corpus.sh sets them up"
fi
if [ "${1:-}" != full ]; then
  job opponent test_opponent_diff.gd OPP=1 TICKS=500 "NEED=near 1,contact,new piece,braking,shift"
else
  job opponent test_opponent_diff.gd TICKS=1500 "NEED=near 1,near 2,contact,new piece,braking,shift"
  job opponent_finish test_opponent_diff.gd OPP=6 TICKS=4000 "NEED=near 1,near 2,contact,finish,new piece,lap,braking,shift"
  # every element, in JOBS parts
  IDS=$(PARTS=$JOBS python3 -c '
import os, sys
sys.path.insert(0, "tools")
from track_table import element_ids
ids, n = element_ids(), int(os.environ["PARTS"])
print(" ".join(",".join(str(x) for x in ids[k::n]) for k in range(n)))
')
  k=0
  for part in $IDS; do job "elements_$k" test_physics_diff.gd "ELEMENTS=$part"; k=$((k + 1)); done
  for id in $(python3 -c 'import sys; sys.path.insert(0, "tools"); from track_table import TERRAIN_IDS; print(*TERRAIN_IDS)'); do job "terrain_$id" test_physics_diff.gd "TERRAIN=$id"; done
  job random_default test_physics_diff.gd RANDOM=2500 SEED=1
  for f in tracks/validation/*.TRK; do
    job "random_$(basename "$f" .TRK)" test_physics_diff.gd "TRACK=validation/$(basename "$f")" RANDOM=2500 SEED=1
  done
fi
wait
sort -k2 -o "$OUT/results.log" "$OUT/results.log"
echo "outputs in $OUT/"
[ -s "$OUT/results.log" ] || { echo "no job matches ONLY=${ONLY:-}"; exit 2; }
! grep -q "^FAIL" "$OUT/results.log"
