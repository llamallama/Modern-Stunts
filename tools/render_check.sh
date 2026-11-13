#!/bin/bash
# Renders a fixed set of pictures with one build, for before/after comparisons of a change that must not alter
# the output: --cams views of tracks/all_items_1..3, terrain_all and corkscrew (and the labels), the hill
# sequence, --drive-shots in every camera mode (intro, dashboard, crash cracks, explosion, debris, sinking, a
# custom car), a scripted replay through the Movie Maker (camera keys, dashboard key, restart) and a few shapes
# of the review gallery.
# Clouds are fixed (--cloud-random=5) and frame times too (--fixed-fps 20, for the animated shapes), so two runs of the same build give identical pictures.
# Usage: [ONLY=regex] tools/render_check.sh BUILD OUTDIR, then tools/compare_pictures.sh OUTDIR_A OUTDIR_B.
# Runs JOBS game windows at once (default half the threads), fewer while the load is high; a picture whose size
# is not the window size (many windows at once sometimes ignore it) is rendered again; Godot's own --windowed
# --resolution start the window at its size, which --window alone did not do with many windows at once. STUNTS_DIR as for the game.
set -u
cd "$(dirname "$0")/.."
BIN=$1
OUT=$2
DATA="${STUNTS_DIR:-$HOME/Downloads/stunts}"
JOBS=${JOBS:-$(( $(nproc) / 2 ))}
W=1920x1440
rm -rf "$OUT"
mkdir -p "$OUT"

# name|expected picture size|game flags (after --data-dir)
RUNS=()
GRID="15,330,15,0,-1.5708;15,90,-3,0,-0.7;15,90,33,3.1416,-0.7;5,3,5,0,-0.2;15,3,10,0.8,-0.15;25,4,20,3.1416,-0.2;10,2,25,-1.5,-0.1;20,1.5,14,2.2,-0.05"
for t in all_items_1 all_items_2 all_items_3 terrain_all; do
  RUNS+=("cams_$t|$W|--track=tracks/$t.trk --cams=$GRID")
done
RUNS+=("cams_corkscrew|$W|--track=tracks/corkscrew.trk --cams=15,12,-3,0,-0.5;15,3,-1,0,-0.15;14,4,2,-0.6,-0.2;16.5,2,3,0.5,-0.1;15,1,4,0,0,0.3")
RUNS+=("labels|$W|--track=tracks/all_items_1.trk --labels --cams=15,330,15,0,-1.5708;15,40,-3,0,-0.6")
RUNS+=("sequence|$W|--sequence=@")
SHOTS=--drive-shots=100,250,400,550
RUNS+=("drive_intro|$W|--input=0 --drive-shots=1,20,60,100,150,250")
for m in 0 1 2 3; do RUNS+=("drive_cam$m|$W|--input=1 --camera=$m $SHOTS"); done
RUNS+=("drive_nodash|$W|--input=9 --camera=0 --dash=0 $SHOTS")
RUNS+=("drive_nodash2|$W|--input=5 --camera=2 --dash=0 $SHOTS")
RUNS+=("crash_cam0|$W|--input=1 --camera=0 --crash-at=200 --drive-shots=150,205,230,300,400")
RUNS+=("crash_cam2|$W|--input=1 --camera=2 --crash-at=200 --drive-shots=150,205,230,300,400")
RUNS+=("crash_cam3|$W|--input=1 --camera=3 --crash-at=200 --drive-shots=205,230,300")
RUNS+=("sink_cam0|$W|--input=1 --camera=0 --crash-at=200 --crash-kind=2 --drive-shots=205,230,260,300")
RUNS+=("sink_cam2|$W|--input=1 --camera=2 --crash-at=200 --crash-kind=2 --drive-shots=205,260")
RUNS+=("place|$W|--input=1 --camera=2 --place=15,10,0 --drive-shots=20,80")
# draw_ingame_text on the default track (start tile col 7, row 5, facing north): turn arrows, Wrong Way,
# the penalty text after a shortcut; and the finish with the final time (placed just before the gate)
RUNS+=("msg_arrows|$W|--input=5 --camera=0 --place=7.5,5.5,0 --drive-shots=60,90")
RUNS+=("msg_wrongway|$W|--input=1 --camera=0 --place=7.5,5.5,180 --drive-shots=90")
RUNS+=("msg_penalty|$W|--input=1 --camera=0 --place=7.5,9.5,0 --drive-shots=160")
RUNS+=("finish|$W|--input=1 --camera=0 --place=7.5,4.2,0 --drive-shots=100,140")
RUNS+=("terr|$W|--input=5 --camera=2 --car=TERR $SHOTS")
RUNS+=("ramps|$W|--input=1 --camera=1 --track=tracks/ramp_s.trk $SHOTS")
RUNS+=("replay|960x720|@replay")
# the review gallery's shape views (game/gallery.gd), a few shapes with lines, paints and animation
for shape in fini wind loop barn tenn sigl; do RUNS+=("gallery_$shape|1280x720|@gallery $shape"); done

# The replay: accelerate, steer, brake, every camera key, the dashboard key and a restart.
REPLAY="$OUT/replay.txt"
cat > "$REPLAY" <<EOF
# stunts recording v1, 20 ticks per second
flag window=960x720
flag cloud-random=5
i 0 0
i 30 1
i 140 9
i 170 1
i 220 5
i 240 2
i 260 1
e 60 c
e 90 c
e 120 c
e 150 c
e 180 3
e 200 d
e 230 2
e 250 d
e 280 4
e 300 r
e 330 1
end 380
EOF

wait_slot() {  # until fewer than JOBS runs are going and the load average is below the thread count
  while true; do
    local running load
    running=$(jobs -rp | wc -l)
    load=$(cut -d. -f1 /proc/loadavg)
    if [ "$running" -ge "$JOBS" ]; then wait -n
    elif [ "$running" -gt 0 ] && [ "$load" -ge "$(nproc)" ]; then sleep 1
    else return; fi
  done
}
run() {  # one entry of RUNS
  local name size flags dir
  IFS='|' read -r name size flags <<< "$1"
  dir="$OUT/$name"
  rm -rf "$dir"; mkdir -p "$dir"
  if [ "${flags%% *}" = "@gallery" ]; then
    GALLERY_ONLY=${flags#* } timeout 300 "$BIN" --windowed --resolution "$size" --fixed-fps 20 -- --data-dir="$DATA" --cloud-random=5 --gallery="$dir" --track=tracks/gallery_empty.trk > "$OUT/log_$name.txt" 2>&1
  elif [ "$flags" = "@replay" ]; then
    timeout 300 "$BIN" --windowed --resolution "$size" --write-movie "$PWD/$dir/f.png" --fixed-fps 20 -- --data-dir="$DATA" --replay="$REPLAY" > "$OUT/log_$name.txt" 2>&1
    rm -f "$dir"/*.wav
  else
    flags=${flags//@/$dir}
    # shellcheck disable=SC2086
    timeout 300 "$BIN" --windowed --resolution "$size" --fixed-fps 20 -- --data-dir="$DATA" --window=$W --cloud-random=5 $flags --out="$dir" > "$OUT/log_$name.txt" 2>&1
  fi
}
size_ok() {  # every picture of an entry has the expected size and there is at least one
  local name size f n=0
  IFS='|' read -r name size _ <<< "$1"
  for f in $(find "$OUT/$name" -name '*.png'); do
    [ -f "$f" ] || return 1
    [ "${f##*/}" = sheet.png ] && continue  # the sequence's contact sheet has its own size
    file "$f" | grep -q "${size/x/ x }," || return 1
    n=$((n + 1))
  done
  [ $n -gt 0 ]
}
# ONLY=<regex>: just the runs whose name matches, for a change that cannot affect the others
TODO=()
for r in "${RUNS[@]}"; do [[ "${r%%|*}" =~ ${ONLY:-.} ]] && TODO+=("$r"); done
for attempt in 1 2 3 4 5 6; do  # each retry with half as many windows at once, the last three one at a time
  [ $attempt -gt 1 ] && JOBS=$(( JOBS > 2 ? JOBS / 2 : 1 ))
  [ $attempt -ge 4 ] && JOBS=1
  for r in "${TODO[@]}"; do wait_slot; run "$r" & done
  wait
  RETRY=()
  for r in "${TODO[@]}"; do size_ok "$r" || RETRY+=("$r"); done
  TODO=("${RETRY[@]}")
  [ ${#TODO[@]} -eq 0 ] && break
  echo "wrong size or missing, rendering again: $(for r in "${TODO[@]}"; do echo -n "${r%%|*} "; done)"
done
for r in "${TODO[@]}"; do echo "FAILED ${r%%|*} (see $OUT/log_${r%%|*}.txt)"; done
grep -l "SCRIPT ERROR\|Parse Error" "$OUT"/log_*.txt 2>/dev/null | sed 's/^/script errors in /'
echo "$(find "$OUT" -name '*.png' | wc -l) pictures in $OUT"
