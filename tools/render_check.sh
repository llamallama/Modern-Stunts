#!/bin/bash
# Renders a fixed set of pictures with one build, for before/after checks;
# usage and env vars in docs/tools.md
set -u
cd "$(dirname "$0")/.."
BIN=$1
OUT=$2
DATA="${STUNTS_DIR:-$HOME/Downloads/stunts}"
source tools/headroom.sh  # LOAD_MAX, wait_slot
source tools/xvfb.sh  # xvfb SIZE
JOBS=${JOBS:-$(( NPROC / 2 < LOAD_MAX ? NPROC / 2 : LOAD_MAX ))}
cap_game_threads
W=1920x1440
GALLERY_SIZE=$(sed -n 's/^const SIZE := Vector2i(\([0-9]*\), \([0-9]*\)).*/\1x\2/p' game/gallery.gd)  # the pictures' size
mkdir -p "$OUT"

# name|expected picture size|game flags (after --data-dir)
RUNS=()
GRID="15,330,15,0,-1.5708;15,90,-3,0,-0.7;15,90,33,3.1416,-0.7"
TRACKS=()
for f in tracks/all_items_*.trk; do TRACKS+=("$(basename "$f" .trk)"); done
TRACKS+=(terrain_all)
for t in "${TRACKS[@]}"; do
  RUNS+=("cams_$t|$W|--track=tracks/$t.trk --cams=$GRID")
done
# A close view from the south-west of every cell (gen_test_tracks.py), one run
# per row; pictures named <hex id>_<shape>.png, or T<id>.png for terrain
CELL=960x720
mapfile -t CELLRUNS < <(python3 - "$CELL" "${TRACKS[@]}" <<'PY'
import itertools, math, sys
sys.path.insert(0, 'tools')
from test_cells import SIZE, cells
from track_table import TABLE as table
TILE = 10.24
OFFSET_SPAN, OFFSET_TILE = 1.1, 0.8  # framing choice: tiles south-west of the target
HEIGHT_PER_OFFSET = 9.0  # framing choice: world units of height per tile of offset
YAW = -math.pi / 4
for t in sys.argv[2:]:
    data = open('tracks/%s.trk' % t, 'rb').read()
    for k, (n, row) in enumerate(itertools.groupby(cells(), key=lambda cell: cell[1])):
        cams, names = [], []
        for c, _ in row:
            r = SIZE - 1 - n  # item file row of the anchor tile (terrain file row n)
            if t == 'terrain_all':
                ident = data[SIZE * SIZE + 1 + n * SIZE + c]
                span, name = 0, 'T%d' % ident
            else:
                ident = data[r * SIZE + c]
                span, name = int(table[ident][4]) if ident else 0, '%02x_%s' % (ident, table[ident][0])
            if not ident:
                continue
            x = c + (1.0 if span & 2 else 0.5)  # 2: also the tile to the east
            z = r + (0.0 if span & 1 else 0.5)  # 1: also the row to the south
            a = OFFSET_SPAN if span else OFFSET_TILE
            h = a * HEIGHT_PER_OFFSET
            cams.append('%.2f,%.1f,%.2f,%.4f,%.4f' % (x - a, h, z - a, YAW, -math.atan2(h, a * math.sqrt(2) * TILE)))
            names.append(name)
        if cams:
            print('cells_%s_%d|%s|--track=tracks/%s.trk --cams=%s|%s' % (t, k, sys.argv[1], t, ';'.join(cams), ','.join(names)))
PY
)
RUNS+=("${CELLRUNS[@]}")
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
# draw_ingame_text on the default track (start: col 7, row 5, facing north):
# arrows, Wrong Way, penalty, and the final time placed just before the gate
RUNS+=("msg_arrows|$W|--input=5 --camera=0 --place=7.5,5.5,0 --drive-shots=60,90")
RUNS+=("msg_wrongway|$W|--input=1 --camera=0 --place=7.5,5.5,180 --drive-shots=90")
RUNS+=("msg_penalty|$W|--input=1 --camera=0 --place=7.5,9.5,0 --drive-shots=160")
RUNS+=("finish|$W|--input=1 --camera=0 --place=7.5,4.2,0 --drive-shots=100,140")
RUNS+=("terr|$W|--input=5 --camera=2 --car=TERR $SHOTS")
RUNS+=("ramps|$W|--input=1 --camera=1 --track=tracks/ramp_s.trk $SHOTS")
RUNS+=("replay|960x720|@replay")
# the review gallery (game/gallery.gd): shapes with lines, paints, animation
for shape in fini wind loop barn tenn sigl; do RUNS+=("gallery_$shape|$GALLERY_SIZE|@gallery $shape"); done

clear_run() {  # NAME: deletes the files a run writes, then its empty folders
  rm -f "$OUT/log_$1.txt"
  [ -d "$OUT/$1" ] || return 0
  find "$OUT/$1" -type f \( -name '*.png' -o -name '*.wav' -o -name .failed \
    -o -name ground_sky.txt \) -delete
  find "$OUT/$1" -depth -type d -empty -delete
}
for r in "${RUNS[@]}"; do clear_run "${r%%|*}"; done
rm -f "$OUT/replay.txt"

# The replay: accelerate, steer, brake, every camera key, dashboard, restart.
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

game_run() {  # a run that timed out (124) or crashed (a signal) leaves a marker
  timeout 300 "$@"
  local s=$?
  if [ $s -eq 124 ] || [ $s -gt 128 ]; then touch "$dir/.failed"; fi
}
run() {  # one entry of RUNS
  local name size flags names dir i XPID
  IFS='|' read -r name size flags names <<< "$1"
  dir="$OUT/$name"
  mkdir -p "$dir"
  xvfb "$size" || return 1
  if [ "${flags%% *}" = "@gallery" ]; then
    GALLERY_ONLY=${flags#* } game_run "$BIN" --display-driver x11 --audio-driver Dummy --windowed --resolution "$size" --fixed-fps 20 -- --data-dir="$DATA" --cloud-random=5 --gallery="$dir" --track=tracks/gallery_empty.trk > "$OUT/log_$name.txt" 2>&1
  elif [ "$flags" = "@replay" ]; then
    # Movie Maker records at project.godot's size override: an override.cfg
    # beside the build sets this run's; one already there is put back after
    local cfg; cfg="$(dirname "$BIN")/override.cfg"
    trap 'rm -f "$cfg"; [ -e "$cfg.keep" ] && mv "$cfg.keep" "$cfg"' EXIT
    [ -e "$cfg" ] && mv "$cfg" "$cfg.keep"
    printf '[display]\n\nwindow/size/window_width_override=%s\nwindow/size/window_height_override=%s\n' \
      "${size%x*}" "${size#*x}" > "$cfg"
    game_run "$BIN" --display-driver x11 --audio-driver Dummy --windowed --resolution "$size" --write-movie "$(cd "$dir" && pwd)/f.png" --fixed-fps 20 -- --data-dir="$DATA" --replay="$REPLAY" > "$OUT/log_$name.txt" 2>&1
    rm -f "$cfg"; [ -e "$cfg.keep" ] && mv "$cfg.keep" "$cfg"
    trap - EXIT
    rm -f "$dir"/*.wav
  else
    flags=${flags//@/$dir}
    # shellcheck disable=SC2086
    game_run "$BIN" --display-driver x11 --audio-driver Dummy --windowed --resolution "$size" --fixed-fps 20 -- --data-dir="$DATA" --window="$size" --cloud-random=5 $flags --out="$dir" > "$OUT/log_$name.txt" 2>&1
  fi
  kill "$XPID"; wait "$XPID" 2>/dev/null
  if [ -n "$names" ]; then  # cam_NN.png -> the name of what it shows
    i=0
    for n in ${names//,/ }; do
      [ -f "$dir/$(printf cam_%02d.png $i)" ] && mv "$dir/$(printf cam_%02d.png $i)" "$dir/$n.png"
      i=$((i + 1))
    done
  fi
}
rendered() {  # the run ended and its pictures exist, at its size, not one colour
  local name size names f colours n=0
  IFS='|' read -r name size _ names <<< "$1"
  [ -e "$OUT/$name/.failed" ] && return 1
  for f in ${names//,/ }; do [ -f "$OUT/$name/$f.png" ] || return 1; done
  for f in $(find "$OUT/$name" -name '*.png'); do
    [ -f "$f" ] || return 1
    [ "${f##*/}" = sheet.png ] && continue  # the sequence's contact sheet has its own size
    file "$f" | grep -q "${size/x/ x }," || return 1
    colours=$(identify -format %k "$f" 2> /dev/null)
    [ "${colours:-0}" -gt 1 ] || { echo "one colour or unreadable: $f"; return 1; }
    n=$((n + 1))
  done
  [ $n -gt 0 ]
}
# ONLY=<regex>: just the runs whose names match
TODO=()
for r in "${RUNS[@]}"; do [[ "${r%%|*}" =~ ${ONLY:-.} ]] && TODO+=("$r"); done
cap_game_threads
for r in "${TODO[@]}"; do [ "${r##*|}" = "@replay" ] && continue; wait_slot; run "$r" & done
wait
for r in "${TODO[@]}"; do [ "${r##*|}" = "@replay" ] && run "$r"; done  # alone: override.cfg
FAILED=()
for r in "${TODO[@]}"; do rendered "$r" || FAILED+=("$r"); done
TODO=("${FAILED[@]}")
for r in "${TODO[@]}"; do echo "FAILED ${r%%|*} (see $OUT/log_${r%%|*}.txt)"; done
grep -l "SCRIPT ERROR\|Parse Error" "$OUT"/log_*.txt 2>/dev/null | sed 's/^/script errors in /'
echo "$(find "$OUT" -name '*.png' | wc -l) pictures in $OUT"
if [ ${#TODO[@]} -eq 0 ] && ! grep -lq "SCRIPT ERROR\|Parse Error" "$OUT"/log_*.txt 2>/dev/null; then
  echo "PASS: every picture was rendered; this does not say that any is right"
else
  exit 1
fi
