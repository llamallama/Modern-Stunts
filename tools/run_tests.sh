#!/bin/bash
# Runs the headless checks against the original's code. Usage: [ONLY=regex] tools/run_tests.sh [full]
#   default: track check, interpreter tests (BtoVm and the C++ one), camera test, player_op tail test (default track and
#            V01ROAD), physics test on the default track, the gate/sign/map-edge drives and four elements,
#            the car-car collisions, the 3D intro's drive, one opponent driver for 500 ticks, the first 5
#            corpus replays against the original's dumps (when tools/replay_corpus.sh has set them up; a few
#            minutes);
#   full:    also every opponent driver for 1500 ticks, one to its finish, every element, every terrain id and
#            random drives on all tracks (hours).
# ONLY=regex runs only the tests whose names match (e.g. ONLY="physics|camera"; the names are the job lines below).
# Every test runs in one container (started and imported once, podman exec per test), JOBS at once (default three
# quarters of the threads), fewer while the system load is high.
# STUNTS_DIR is the original game folder (default ~/Downloads/stunts). Run from anywhere.
cd "$(dirname "$0")/.."
DATA="${STUNTS_DIR:-$HOME/Downloads/stunts}"
IMAGE=docker.io/barichello/godot-ci:4.7.2
OUT=scratch/tests
JOBS=${JOBS:-$(( $(nproc) * 3 / 4 ))}
mkdir -p "$OUT"
CONTAINER="stunts-tests-$$"
godot_run() {  # name, script, env pairs...
  local name=$1 script=$2; shift 2
  local envs=()
  for e in "$@"; do envs+=(-e "$e"); done
  podman exec "${envs[@]}" "$CONTAINER" godot --headless --script "res://tools/$script" > "$OUT/$name.txt" 2>&1
  local code=$?
  local last
  last=$(grep -v "ObjectDB\|cleanup\|resources still\|clear (\|PagedAllocator\|^$" "$OUT/$name.txt" | tail -1 | cut -c1-200)
  if [ $code -eq 0 ] && ! grep -q "SCRIPT ERROR\|Parse Error" "$OUT/$name.txt"; then echo "PASS $name: $last"; else echo "FAIL $name: $last"; fi | tee -a "$OUT/results.log"
}
wait_slot() {  # until fewer than JOBS tests run and the load average is below the thread count
  while true; do
    local running load
    running=$(jobs -rp | wc -l)
    load=$(cut -d. -f1 /proc/loadavg)
    if [ "$running" -ge "$JOBS" ]; then wait -n
    elif [ "$running" -gt 0 ] && [ "$load" -ge "$(nproc)" ]; then sleep 1
    else return; fi
  done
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
podman run -d --rm --name "$CONTAINER" -e STUNTS_DIR=/data/ -v "$DATA":/data:Z -v "$PWD":/work:Z "${CORPUS[@]}" \
  -w /work/game "$IMAGE" sleep infinity > /dev/null
trap 'podman stop -t 0 "$CONTAINER" > /dev/null 2>&1' EXIT
podman exec "$CONTAINER" godot --headless --import > /dev/null 2>&1
job check_tracks check_tracks.gd
job vm test_vm.gd
job vm_native test_vm.gd VM=native
job camera test_camera_diff.gd
job guide_default test_guide_diff.gd
job guide_v01 test_guide_diff.gd TRACK=validation/V01ROAD.TRK
job physics_default test_physics_diff.gd
job physics_extra test_physics_diff.gd EXTRA=1
job physics_elements test_physics_diff.gd ELEMENTS=85,52,36,34 LANES=0,-150,150
job physics_opponent test_physics_diff.gd OPP=1 TICKS=600
job opponent_intro test_opponent_diff.gd MODE=intro TICKS=460
[ ${#CORPUS[@]} -gt 0 ] && job replay_corpus replay_corpus.gd COUNT=5 RPLS=/rpls.zip BINS=/oracles/BINs.zip
if [ "${1:-}" != full ]; then
  job opponent test_opponent_diff.gd OPP=1 TICKS=500
else
  job opponent test_opponent_diff.gd TICKS=1500
  job opponent_finish test_opponent_diff.gd OPP=6 TICKS=4000
  # every element, in JOBS parts
  IDS=$(PARTS=$JOBS python3 -c '
import os, re
src = open("game/sim/track_objects.gd").read().split("const TERRAIN")[0]
rows = re.findall(r"\[\"([^\"]*)\", (-?\d+), (\d+), (-?\d+), (\d+), (\d+)\]", src)
ids = [i for i, r in enumerate(rows) if i and not r[0].startswith("?")]
n = int(os.environ["PARTS"])
print(" ".join(",".join(str(x) for x in ids[k::n]) for k in range(n)))
')
  k=0
  for part in $IDS; do job "elements_$k" test_physics_diff.gd "ELEMENTS=$part"; k=$((k + 1)); done
  for id in $(seq 1 18); do job "terrain_$id" test_physics_diff.gd "TERRAIN=$id"; done
  job random_default test_physics_diff.gd RANDOM=2500 SEED=1
  for f in tracks/validation/*.TRK; do
    job "random_$(basename "$f" .TRK)" test_physics_diff.gd "TRACK=validation/$(basename "$f")" RANDOM=2500 SEED=1
  done
fi
wait
sort -k2 -o "$OUT/results.log" "$OUT/results.log"
echo "outputs in $OUT/"
! grep -q "^FAIL" "$OUT/results.log"
