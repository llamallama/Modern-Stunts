#!/bin/bash
# Runs the headless checks against the original's code. Usage: tools/run_tests.sh [full]
#   default: track check, interpreter test, camera test, physics test on the default track,
#            the gate/sign/map-edge drives and four elements (a few minutes);
#   full:    also every element, every terrain id and random drives on all tracks (hours; six at a time).
# STUNTS_DIR is the original game folder (default ~/Downloads/stunts). Run from anywhere.
cd "$(dirname "$0")/.."
DATA="${STUNTS_DIR:-$HOME/Downloads/stunts}"
IMAGE=docker.io/barichello/godot-ci:4.4
OUT=scratch/tests
mkdir -p "$OUT"
godot_run() {  # name, script, env pairs...
  local name=$1 script=$2; shift 2
  local envs=()
  for e in "$@"; do envs+=(-e "$e"); done
  podman run --rm -e STUNTS_DIR=/data/ "${envs[@]}" -v "$DATA":/data:Z -v "$PWD":/work:Z -w /work/game "$IMAGE" \
    godot --headless --script "res://tools/$script" > "$OUT/$name.txt" 2>&1
  local code=$?
  local last
  last=$(grep -v "ObjectDB\|cleanup\|resources still\|clear (\|PagedAllocator\|^$" "$OUT/$name.txt" | tail -1 | cut -c1-200)
  if [ $code -eq 0 ] && ! grep -q "SCRIPT ERROR\|Parse Error" "$OUT/$name.txt"; then echo "PASS $name: $last"; else echo "FAIL $name: $last"; fi | tee -a "$OUT/results.log"
}
: > "$OUT/results.log"
podman run --rm -v "$PWD":/work:Z -w /work/game "$IMAGE" godot --headless --import > /dev/null 2>&1
godot_run check_tracks check_tracks.gd
godot_run vm test_vm.gd
godot_run camera test_camera_diff.gd
godot_run physics_default test_physics_diff.gd
godot_run physics_extra test_physics_diff.gd EXTRA=1
godot_run physics_elements test_physics_diff.gd ELEMENTS=85,52,36,34 LANES=0,-150,150
if [ "${1:-}" = full ]; then
  IDS=$(python3 - <<'PY'
import re
src = open('game/sim/track_objects.gd').read().split('const TERRAIN')[0]
rows = re.findall(r'\["([^"]*)", (-?\d+), (\d+), (-?\d+), (\d+), (\d+)\]', src)
ids = [i for i, r in enumerate(rows) if i and not r[0].startswith('?')]
print(' '.join(','.join(str(x) for x in ids[k::6]) for k in range(6)))
PY
)
  k=0
  for part in $IDS; do godot_run "elements_$k" test_physics_diff.gd "ELEMENTS=$part" & k=$((k + 1)); done
  wait
  for t in 1 4 7 10 13 16; do
    ( for id in $t $((t + 1)) $((t + 2)); do godot_run "terrain_$id" test_physics_diff.gd "TERRAIN=$id"; done ) &
  done
  wait
  godot_run random_default test_physics_diff.gd RANDOM=2500 SEED=1 &
  n=0
  for f in tracks/validation/*.TRK; do
    godot_run "random_$(basename "$f" .TRK)" test_physics_diff.gd "TRACK=validation/$(basename "$f")" RANDOM=2500 SEED=1 &
    n=$((n + 1)); [ $((n % 6)) -eq 0 ] && wait
  done
  wait
fi
echo "outputs in $OUT/"
! grep -q "^FAIL" "$OUT/results.log"
