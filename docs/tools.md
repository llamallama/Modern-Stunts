# Tools

The project's build scripts, checks and generators: what each does, how to run it and the
environment variables it reads. Every script runs from any folder unless its section says
otherwise. `STUNTS_DIR` is always the original game's folder (default `~/Downloads/stunts`).

## Building

### build.sh

`[RELEASE=1] ./build.sh [Linux|Windows ...]` exports the game with Godot in a podman container
(default: both presets).

- Without `RELEASE`, debug exports go to `build/linux/` and `build/windows/`. They have
  `Debug.ENABLED`: the free camera, car reset and the debug flags.
- `RELEASE=1` makes release exports in `build/release/linux/` and `build/release/windows/`.
- A Linux export runs `native/build.sh` first.
- `GODOT_IMAGE`: the container image (default `docker.io/barichello/godot-ci:4.7.2`).

### native/build.sh

`native/build.sh` builds `game/bin/libstunts_native.linux.x86_64.so` in a compiler image
(`localhost/stunts-native`, from `native/Containerfile`). The library holds the sound machine, the
AdLib chip, the MT-32 and the native interpreter core. The first run fetches godot-cpp 4.4, ymfm
and Munt (libmt32emu 2.7.3) into `native/third_party/`, writes Munt's `config.h` and builds the
image.

## Checks

### tools/headroom.sh

Every tool that runs jobs in parallel sources this file; `tools/editor_compare/runner.py` mirrors
it in Python. Together they leave `HEADROOM` threads free for everything else on the machine.

- `HEADROOM`: threads to leave free (default a quarter of them, at least 2). `LOAD_MAX` is the
  number of threads less `HEADROOM`.
- A tool starts a job only while the system is less busy than `LOAD_MAX`, except its first job, so
  it never waits forever behind other work. Busy is the higher of the 1-minute load average and
  the number of processes running now, because the load average takes a minute to see a new job.
- `SETTLE`: seconds between two starts (default 3), so that the last job's threads count before
  the next one starts.
- Game windows render in software (Mesa's llvmpipe). Each of `JOBS` windows gets its share of
  `LOAD_MAX` as `LP_NUM_THREADS`.

### tools/run_tests.sh

`[ONLY=regex] tools/run_tests.sh [full]` runs the headless checks against the original's code.

- The default run takes minutes. It runs the track check, the interpreter tests (`BtoVm` and the
  C++ core), the camera test, the player_op tail test (default track and `V01ROAD`), the physics
  tests (default track; gates, signs and map edges; four elements; car against car), the 3D
  intro's drive, one opponent driver for 500 ticks, the leak check, the plugin switch check and the
  bad file check. It also runs the first 5 corpus replays when `tools/replay_corpus.sh` has set
  them up.
- `full` also runs every opponent driver for 1500 ticks, one to its finish, every element, every
  terrain id and random drives on all tracks. It takes hours.
- `ONLY`: run only the tests whose names match (for example `ONLY="physics|camera"`). The names
  are the `job` lines in the script.
- `JOBS`: tests at once (default `LOAD_MAX`). All tests run in one container, started and
  imported once.
- `TIME_LIMIT`: seconds per test (default 1800, `full` 14400). A test that runs longer fails. A test
  also fails on any engine or script error it logs.
- Output: `scratch/tests/NAME.txt` per test and `scratch/tests/results.log`.

### tools/replay_corpus.sh

`[COUNT=N] [NAMES=0001,0002] [JOBS=N] tools/replay_corpus.sh` plays Chocolate Stunts' 6907 replays
and compares the port's state with the original's own state on every tick
(`game/tools/replay_corpus.gd`). All of them must match.

- Needs the Chocolate clone (`scratch/chocolate/repo`, its `replays.zip` and car packs) in the main
  checkout's `scratch/`.
- Downloads the state dumps, `BINs.zip` of github.com/CommonLoon102/restunts4d-oracles v1.0.5
  (1.35 GB), into `scratch/oracles/` when they are missing.
- Copies the cars once, with upper-case names, into `scratch/oracles/cars/`: the game folder's, the
  project's `cars/` and Chocolate's packs.
- `COUNT`: only the first N replays. `NAMES`: only these replays.
- `JOBS`: shards at once (default `LOAD_MAX`); there are four shards per job.
- Without `game/bin/` (the native library) it runs about 15 times slower.
- Progress: one line every 10 seconds, and each replay's line in
  `scratch/replay_corpus/shard_*.txt` as it ends.
- At the end, `scratch/replay_corpus/` holds `differs.txt`, `skipped.txt` and `errors.txt`
  (replays during which the port logged script errors).

### tools/render_check.sh

`[ONLY=regex] [JOBS=N] tools/render_check.sh BUILD OUTDIR` renders a fixed set of pictures with one
build. Use it before and after a change that must not alter the output, then compare the two
folders with `tools/compare_pictures.sh`.

- The pictures: camera views of `tracks/all_items_1..3`, `terrain_all` (overviews and a close view
  of every cell) and `corkscrew`, the labels, the hill sequence, drive shots in every camera mode
  (intro, dashboard, crash cracks, explosion, debris, sinking, a custom car, in-race messages), a
  scripted replay through Godot's Movie Maker and a few shapes of the review gallery.
- Clouds are fixed (`--cloud-random=5`) and so are frame times (`--fixed-fps 20`), so two runs of
  the same build give identical pictures.
- `ONLY`: run only the runs whose names match.
- `JOBS`: game windows at once (default half the threads, at most `LOAD_MAX`). Each window has its
  own Xvfb display the size of the window. Rendering is in software, so compare only with pictures
  from this script.
- A picture of the wrong size is rendered again, with fewer windows at once.
- Output: `OUTDIR/RUN/*.png` and `OUTDIR/log_RUN.txt`.

### tools/compare_pictures.sh

`tools/compare_pictures.sh A B` compares every `.png` under `A` with the same path under `B`, pixel
by pixel, after their sizes. It prints `MISSING`, `SIZE` and `DIFF` lines and a count, and exits 1
if anything differs.

### tools/screen_check.sh

`tools/screen_check.sh BUILD [OUTDIR]` (default `scratch/screen_check`) drives a build through the
title pictures, the 3D intro and a few menus. It runs one window at 1920x1440 on its own Xvfb
display, with `--input-script` and `--fixed-fps 20`.

- At each step it saves the window's real picture (the viewport's texture, not the menu's pixels).
- The steps: the "prod" picture, the "titl" picture, three moments of the 3D intro, Enter to the
  main menu, the pointer on the Option button, a click into the Options menu, Escape back.
- It fails when two pictures in a row are the same file. That catches a screen that froze on its
  first picture.

### tools/inspection.sh

`tools/inspection.sh [ID ...]` renders one picture per car with eight views of it, then opens every
picture in one Loupe window (the arrow keys go from car to car). Run it only for "inspection time".

- Top row: front-right, front-left, rear-right and rear-left at 45 degrees. Bottom row: the same
  four at 28 degrees off the nose or tail. The camera is 15 degrees up and 1.45 bounding radii
  away (`VIEWS` in `game/gallery.gd`).
- Default cars: 20, which always include MCMU, TERR, every high resolution H3D car and four each of
  the original's packed cars, the game folder's 3SH cars and the `cars/` folder's 3SH cars. The
  rest are random. Car ids as arguments render only those cars.
- `ALL=1`: every car. `COUNT=N`: N cars instead of 20.
- `JOBS`: cars at once (default half the threads, at most `LOAD_MAX`).
- `INSPECTION_OUT`: the output folder (default `scratch/inspection`, pictures `ID.png`).
- `INSPECTION_BIN`: the build (default `./build/linux/stunts`), for before and after comparisons.
- `INSPECTION_FLAGS`: extra game flags. `--cloud-random=5` fixes the clouds, so runs repeat.
- `INSPECTION_NO_VIEW=1`: do not open Loupe.

### tools/editor_compare/

The track editor's scenarios (`scenarios.txt`) in the original under DOSBox and in ours. Each side
runs many scenarios at once on its own Xvfb displays, on the same schedule. `runner.py`'s
docstring lists the scenario steps.

- `runner.py calibrate`: save the screen signatures (once, or after DOSBox changes).
- `runner.py dosbox [--workers N] [--run NAME] [ID ...]`: the scenarios (default all) in the
  original, in the DOSBox Staging Flatpak. `--workers`: default 8, at most `LOAD_MAX`. `--run`:
  default `latest`.
- `runner.py godot [--workers N] [--run NAME] [ID ...]`: the same in ours (`GODOT_BUILD`, default
  `build/linux/stunts`, a debug build).
- `compare.py [RUN]`: writes `scratch/editor_compare/out/RUN/index.html`, the pictures side by side
  with their differing pixels in red, and `report.txt`, which passes or fails each scenario. The
  page opens in the browser unless `NO_OPEN` is set.
- `gen_tracks.py DIR`: writes the generated tracks that some scenarios need. `runner.py` runs it.
- Needs Xvfb, xdotool, xwd and ImageMagick. `STUNTS_DIR` is never written: each scenario runs on a
  fresh copy. `HEADROOM` and `SETTLE` work as in `tools/headroom.sh`.

## Driving the game

### tools/input.sh

Drives a running game by keyboard and mouse through `--input-script` (`game/input_script.gd` lists
the commands).

- `tools/input.sh start [game flags ...]`: launches the game on a fresh command file. Its output
  goes to `$DIR/game.log`. The game needs `--data-dir=PATH` or `STUNTS_DIR`.
- `tools/input.sh send 'CMD' ['CMD' ...]`: appends commands, waits until the game has run them and
  prints what they wrote to `$DIR/commands.txt.log` (log text, errors).
- `tools/input.sh stop`: sends `quit` and waits for the game to end.
- `DIR`: the folder of the command file (default `scratch/input`).
- `GAME`: the build (default `build/linux/stunts`).
- `TIMEOUT`: seconds to wait for a `send` (default 120).
- Relative paths in commands start at this project's root, where the game was launched.

### tools/dosbox.sh

`tools/dosbox.sh [ARGS ...]` runs the original in the DOSBox Staging Flatpak with
`tools/dosbox/stunts.conf` (`~/Downloads` as `C:`, 10000 cycles, `STUNTS_K.EXE`). It passes its
arguments on to DOSBox. `X11=1` runs it under XWayland instead of Wayland.

## Generators

### tools/gen_bto.py

`tools/gen_bto.py RESTUNTS/src/restunts/asm` translates the original's routines into
`game/sim/bto_data.gd` for the interpreter (`game/sim/bto_vm.gd`), with the whole data segment at
its real offsets.

- The track building comes from restunts' `asm/`; the car, camera, opponent, maths and sound
  routines from the original listing (`asmorig/`, beside `asm/`).
- The AdLib driver is restunts' `AD15.DRV`; the MT-32 driver is the game folder's `MT15.DRV`
  (`STUNTS_DIR`). `tools/drv_listing.py` disassembles both.
- `ALL_ERRORS=1`: list every routine that does not translate instead of stopping at the first.

### tools/gen_track_objects.py

`tools/gen_track_objects.py RESTUNTS/src/restunts/asm/dseg.asm game/sim/material_colors.gd >
game/sim/track_objects.gd` generates the track object table and the low-detail shape table, and
the material colours and patterns.

### tools/gen_test_tracks.py

`tools/gen_test_tracks.py` writes test tracks into `tracks/`: every element id
(`all_items_N.trk`) and every terrain id (`terrain_all.trk`), each in its own 3x3 cell, then
`surfaces.trk`, `ramp_s.trk`, `bridge.trk` and `corkscrew.trk`.

### tools/gen_validation_tracks.py

`tools/gen_validation_tracks.py` writes the validation tracks `V01ROAD` to `V19SCENE` into
`tracks/validation/`. Together they place every element the editor can place, and the original
can load them. Run `game/tools/check_tracks.gd` after changing the script.

### tools/gallery.py

`python3 tools/gallery.py [--index-only] [DIR]` (default `gallery/`) builds the review gallery
from `./build/linux/stunts` (run `./build.sh Linux` first): shapes, cars, the validation tracks and
a few sequences. `DIR/index.html` lists every picture with the view it shows. `--index-only` only
rewrites the index.

## Headless tools (game/tools/)

Each runs headless with the podman command in CLAUDE.md (`godot --headless --script res://tools/NAME.gd`, from `game/`), or as a job of `tools/run_tests.sh`. `STUNTS_DIR` is the original game folder, with a trailing slash. All extend `HeadlessTool`: any engine or script error logged during the run (warnings aside) makes the tool exit 1, even when its own verdict was a pass. Exit 2 means a file could not be read.

### game/tools/check_scripts.gd

Compiles every script of the project, which the export does not, so parse and type errors show up as `SCRIPT ERROR` lines. Prints `scripts: N loaded, M failed`. No env vars.

### game/tools/check_tracks.gd

Runs the original's `track_setup` on every file in `tracks/validation/` and prints its verdict; a track that does not print `ok` would be refused by the game. Env: `STUNTS_DIR`.

### game/tools/check_walls.gd

Places each element alone on an empty map, probes a grid over its tiles through `build_track_object` (in BtoVm) and prints the wall indexes found, then each terrain id alone. Ends by comparing them with the immediates `seg004.asm`'s `build_track_object` writes to `wallindex`.

- `IDS=64,65`: only these elements, and no terrain pass (default every element).
- `STEP`: grid step in units (default 32).
- `HEIGHTS=0,60`: probe heights (default 0).

### game/tools/plugin_docs.gd

Writes the generated pages of `docs/plugins/` (hooks, features, sim routines, view entries, input actions, `StuntsPlugin`) from the code's tables. Exit 1 when a page cannot be written.

- `OUT`: the folder to write to (default the project's `docs/plugins`).

### game/tools/replay_corpus.gd

Plays replays through `Race` and compares each tick's player and opponent position, and the end values, with the original's state dumps. Prints one line per replay: `ok`, `DIFFERS` (the first differing tick) or `skipped` (why). Normally run by `tools/replay_corpus.sh`.

- `RPLS`: the replays' zip.
- `BINS`: the dumps' zip (`NNNN.BIN` for `NNNN.rpl`).
- `COUNT`: the first N replays in name order (default all).
- `NAMES=0001,0002`: these replays instead (no extension).
- `SHARD`, `SHARDS`: every SHARDS-th replay from SHARD, for parallel runs.

### game/tools/sound_wav.gd

Drives the COUN car on a track (full throttle from tick 20) with the original's sound running; the check of the sound engine and drivers.

- `TRACK`: a file in `tracks/` (default the game's `DEFAULT.TRK`).
- `TICKS`: ticks to drive (default 200).
- `OUT`: write what it plays to this WAV.
- `PORTS`: write every byte sent to the card to this file, one `sample port value` line each.
- `BACKEND=native|gd`: the machine the sound runs in (default native); both must write the same `PORTS` file.
- `CARD=ad|mt`: AdLib or MT-32 (default ad).
- `CRASH=TICK`: crash the car at that tick.
- `STEER=BITS`: add these input bits from tick 60.
- `HIT=TICK`: a wall hit then, and a hard landing 40 ticks later.
- `SONG=TITL|SLCT|VICT|OVER`: also play that menu song from the start.

### game/tools/test_aero.gd

Runs the original's `setup_aero_trackdata` on every original car's `simd` chunk, for the player's and the opponent's table, and compares the 64 words with `CarData.aero_table`. Env: `STUNTS_DIR`.

### game/tools/test_bad_files.gd

Feeds truncated copies of the game's files and random bytes to `Pack.unpack`, `PackLayout.unpack_with_tail`, `ResFile.from_bytes` and `SidecarText.parse`. Each case must return within 10 s without an error, and a broken sidecar line must be refused. Each case is printed before it runs, so after a hang the last one printed is the culprit.

- `CASES`: random buffers per reader (default 200).
- `SEED`: random seed (default 1).

### game/tools/test_camera_diff.gd

Runs the original's camera code (`sub_2298C`, and `update_frame`'s camera part for modes 1-3) beside `CameraRig` on a scripted drive on `DEFAULT.TRK`, compared tick by tick. Env: `STUNTS_DIR`.

### game/tools/test_guide_diff.gd

Compares `TrackGuide.tail` with the tail of the original's `player_op` tick by tick. The drives are: a scripted drive, an autopilot doing laps, the autopilot from the start heading reversed, and random drives. On `DEFAULT.TRK` every case must come up; other tracks only report a missing one.

- `TRACK`: a file in `tracks/` (default the game's `DEFAULT.TRK`).
- `RANDOM`: number of random drives (default 40).
- `SHOW`: differences printed (default 10).
- `DEBUG=1`: print the autopilot's progress and crashes.

### game/tools/test_leaks.gd

Runs the same race and the 3D intro's drive several times, loading files afresh each round. Fails when the engine's object count after the last round is above the count after the second.

- `ROUNDS`: rounds (default 6, at least 3).
- `TICKS`: ticks of each race and intro (default 600).
- `OPP`: opponent driver (default 1; 0 for none).

### game/tools/test_opponent_diff.gd

Compares `CarSim.opponent_op` with the original's `opponent_op` after every tick. Each driver runs twice: the player chases the opponent, and the opponent races alone while the player waits at the start.

- `TRACK`: a file in `tracks/` (default the game's `DEFAULT.TRK`).
- `MODE=chase|alone`: one drive only (default both). `MODE=intro` runs the 3D intro's drive instead.
- `OPP=1,2`: these drivers (default all).
- `TICKS`: ticks per drive (default 3000).
- `FROM=N`: compare from tick N on; before that only the port runs (much faster).
- `SHOW`: differences printed (default 10).
- `FPS`: the race's frames per second (default 20).
- `RPL=FILE`: a replay's drive instead (a path, or a name in the game folder). This compares the player's `update_car_speed`, `upd_statef20_from_steer_input` and `update_grip`.
- `DEBUG_AT="opp 1 alone t1338"` (or `"rpl t340"`): on that tick, the original's path through `update_player_state`, its wheel and plane data, and the port's wheel debug lines.

### game/tools/test_physics_diff.gd

Compares CarSim's wheel move and object hits with the original's `update_player_state` after every tick. The default is a scripted drive from the start line; the env vars below choose other drives.

- `TRACK`: a file in `tracks/` (default the game's `DEFAULT.TRK`).
- `SCRIPT="ticks:input,..."`: the scripted drive's inputs (bits: 1 accelerate, 2 brake, 4 right, 8 left).
- `SHOW`: differences printed in full (default 10).
- `OPP=N`: driver N races too, in the same car, so the car-car collision is compared. The player chases the opponent for `TICKS` ticks (default 3000).
- `RPL=FILE`: a replay's drive (a path, or a name in the game folder). `FROM=N` compares only from tick N on.
- `RANDOM=TICKS`: random throttle, brake and steering from the start line; `SEED` sets the seed (default 1).
- `EXTRA=1`: drives into the start gate posts, every warning sign and the map edges. `ONLY=TEXT` limits these drives to labels containing TEXT; `VERBOSE=1` prints every drive's end.
- `ELEMENTS=all|64,65`: each element alone on an empty map, driven into from four directions. The options are `QUARTERS=0,2` (directions), `LANES` (sideways offsets in units; default `0,-150,150,-300,300,-450,450`) and `SPEED` (mph, default 60).
- `TERRAIN=all|N`: the same for terrain ids, each under every item in `TERRAIN_ITEMS` (default `0,4,5`).
- `DBGTICK=N` (EXTRA, ELEMENTS, TERRAIN): the port's wheel debug lines on that tick.
- `TRACE=1`: the original's path through the routine at the first difference. `WATCH="label:off,off;..."` also logs local words (bp offsets) at those labels.

### game/tools/test_plugins.gd

Loads the game's own plugins (`res://plugins/`) as a launch does, then switches each off, on and off again. Once a plugin is off, nothing in the host, the registries or the game may still hold its id or object. Exit 2 when a plugin does not load. No env vars.

### game/tools/test_vm.gd

Checks BtoVm itself. It tests every instruction and conditional jump against 8086 rules, and the native maths helpers against the original's code. It also scans the program for jumps on flags the VM does not model.

- `VM=native`: run the instruction and jump checks in the C++ interpreter, and compare its natives with BtoVm's.
