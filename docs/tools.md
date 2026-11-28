# Tools

This page lists the project's build scripts, checks and generators: what each one does, how to run
it and the environment variables it reads. Each script runs from any folder unless its section
says otherwise. `STUNTS_DIR` is always the original game's folder, default `~/Downloads/stunts`.

## Building

### build.sh

`[RELEASE=1] ./build.sh [Linux|Windows ...]` exports the game with Godot in a podman container.
With no preset named, it exports both.

- Without `RELEASE`, it makes debug exports in `build/linux/` and `build/windows/`. A debug export
  has `Debug.ENABLED`: the free camera, the car reset and the debug flags ([flags.md](flags.md)).
- `RELEASE=1` makes release exports in `build/release/linux/` and `build/release/windows/`.
- Each export runs `native/build.sh` first, for its own platform.
- `GODOT_IMAGE`: the container image. Default `docker.io/barichello/godot-ci:4.7.2`.

### native/build.sh

`native/build.sh [linux|windows]` builds the native library in a compiler image,
`localhost/stunts-native`, made from `native/Containerfile`. The default is Linux, which makes
`game/bin/libstunts_native.linux.x86_64.so`. Windows makes
`game/bin/libstunts_native.windows.x86_64.dll` with MinGW. The library holds the sound machine,
the AdLib chip, the MT-32 and the native interpreter core.

The first run fetches godot-cpp 4.4, ymfm and Munt (libmt32emu 2.7.3) into
`native/third_party/` and writes Munt's `config.h`. Every run rebuilds the compiler image when
`native/Containerfile` has changed.

## Parallel jobs

### tools/headroom.sh

Every tool that runs jobs in parallel sources this file. `tools/editor_compare/runner.py` and
`tools/gallery.py` run it and read `LOAD_MAX` and `SETTLE` from its output, so all of them use one
rule. Together they leave `HEADROOM` threads free for the rest of the machine.

- `HEADROOM`: the threads to leave free. Default a quarter of them, at least 2. `LOAD_MAX` is the
  number of threads less `HEADROOM`, at least 1.
- A tool starts a job only while the system is less busy than `LOAD_MAX`. When none of the tool's
  jobs runs, it starts the next one anyway, so it never waits forever behind other work.
- Busy is the higher of the 1-minute load average and the number of processes running now. The
  load average takes a minute to see a new job.
- `SETTLE`: the seconds between two starts, default 3. The threads of the last job then count
  before the next job starts.
- Game windows render in software, with Mesa's llvmpipe. Each of `JOBS` windows gets its share of
  `LOAD_MAX` as `LP_NUM_THREADS`.

## Checks

### tools/run_tests.sh

`[ONLY=regex] tools/run_tests.sh [full]` runs the headless checks against the original's code.

- The default run takes minutes. It runs these tests:
  - the track check
  - the interpreter tests, for `BtoVm` and the C++ core
  - the camera test
  - the player_op tail test, on the default track and on `V01ROAD`
  - the physics tests: the default track, the gates, signs and map edges, four elements, and car
    against car
  - the 3D intro's drive, and one opponent driver for 500 ticks
  - the leak check, the plugin switch check, the bad file check and the attack check
  - the aero test
  - the core names check
  - the frame wait check
  - the first 5 corpus replays, when `tools/replay_corpus.sh` has set them up
- `full` also runs every opponent driver for 1500 ticks, one driver to its finish, every element,
  every terrain id, and random drives on the default track and every validation track. It takes
  hours.
- `ONLY`: runs only the tests whose names match, for example `ONLY="physics|camera"`. The names are
  the `job` lines in the script.
- `JOBS`: the tests at once, default `LOAD_MAX`. All tests run in one container, which starts and
  imports the project once.
- `TIME_LIMIT`: the seconds per test, default 1800, or 14400 with `full`. A test that runs longer
  fails. A test also fails when it exits with an error or logs a script error.
- It exits 2 when no test ran, for example when `ONLY` matches no name.
- Output: `scratch/tests/NAME.txt` for each test, and `scratch/tests/results.log`.

### tools/replay_corpus.sh

`[COUNT=N] [NAMES=0001,0002] [JOBS=N] [PLUGINS=path] tools/replay_corpus.sh` plays the 6907 replays of Chocolate
Stunts. On every tick it compares the port's state with the original's own state
(`game/tools/replay_corpus.gd`). All the replays must match.

- It needs the Chocolate clone, `scratch/chocolate/repo` with its `replays.zip` and car packs, in
  the `scratch/` of the main checkout.
- When the state dumps are missing, it downloads them into `scratch/oracles/`. They are `BINs.zip`
  of github.com/CommonLoon102/restunts4d-oracles v1.0.5, 1.35 GB.
- Once, it copies the cars with upper-case names into `scratch/oracles/cars/`. It copies the cars
  of the main checkout's `cars/` and the cars of Chocolate's packs.
- `COUNT`: only the first N replays. `NAMES`: only these replays.
- `PLUGINS=path`: the race runs through the plugin code with no plugin registered. Without it,
  the race is vanilla. The replays are the original's, so the tool never switches a plugin on.
- `JOBS`: the shards at once, default `LOAD_MAX`. There are four shards per job.
- Without `game/bin/`, the native library, it runs about 15 times slower.
- Progress: one line every 10 seconds. Each replay's line goes to
  `scratch/replay_corpus/shard_*.txt` when the replay ends.
- At the end, `scratch/replay_corpus/` holds `differs.txt`, `skipped.txt` and `errors.txt`.
  `errors.txt` lists the replays during which the port logged script errors.
- It exits 0 only when every replay ran and matched with no script errors. It exits 2 when the
  Chocolate clone is missing or a script does not parse, and 1 otherwise, including skipped replays
  and shards that died.

### tools/render_check.sh

`[ONLY=regex] [JOBS=N] tools/render_check.sh BUILD OUTDIR` renders a fixed set of pictures with one
debug build. It deletes `OUTDIR` first. Run it before and after a change that must not alter the
output. Then compare the two folders with `tools/compare_pictures.sh`.

- The pictures are these:
  - camera views of `tracks/all_items_1` to `3`, `terrain_all` and `corkscrew`. For the first
    four, there are overviews and a close view of every cell.
  - the labels and the hill sequence
  - drive shots in every camera mode: the intro, the dashboard, crash cracks, the explosion,
    debris, sinking, a custom car and in-race messages
  - a scripted replay through Godot's Movie Maker
  - a few shapes of the review gallery
- The clouds are fixed (`--cloud-random=5`) and so are the frame times (`--fixed-fps 20`). Two runs
  of the same build give identical pictures.
- `ONLY`: runs only the runs whose names match.
- `JOBS`: the game windows at once, default half the threads, at most `LOAD_MAX`. Each window has
  its own Xvfb display, the size of the window. The windows render in software, so compare their
  pictures only with pictures from this script.
- Each run starts once. The game waits for its window to reach the size asked for, and quits with an error if it never does.
- The replay runs alone after the others, since it writes an `override.cfg` beside the build.
- It exits 1 when a run ends without its pictures at the right size or a log shows a script error.
- Output: `OUTDIR/RUN/*.png` and `OUTDIR/log_RUN.txt`.

### tools/compare_pictures.sh

`tools/compare_pictures.sh A B` compares every `.png` under `A` with the file at the same path under
`B`. It compares the sizes first, then the pixels with ffmpeg. It prints `MISSING`, `SIZE` and `DIFF`
lines and a count, and exits 1 when anything differs, including a picture ffmpeg cannot read. It
exits 2 when `A` holds no pictures.

- `JOBS`: the shards that run at once, default `LOAD_MAX`. The script splits the pictures into four
  times as many shards. A shard compares its pictures one after another, and ffmpeg decodes each
  picture on one thread.
- `SETTLE`: default 0 here, because one comparison takes a fraction of a second.

### tools/screen_check.sh

`tools/screen_check.sh BUILD [OUTDIR]` drives a debug build through the title pictures, the 3D intro
and a few menus. `OUTDIR` defaults to `scratch/screen_check`, and the script deletes it first. One
window runs at 1920x1440 on its own Xvfb display, with `--input-script` and `--fixed-fps 20`.

- At each step, the script saves the window's real picture: the viewport's texture, not the menu's
  pixels.
- The steps are these: the "prod" picture, the "titl" picture, three moments of the 3D intro, Enter
  to the main menu, the pointer on the Option button, a click into the Options menu, and Escape back.
- The check fails when two pictures in a row are the same file. That catches a screen that froze on
  its first picture. It also fails when a picture is missing or the game exits with an error.
- The script then starts the game three more times. It closes the window during the intro, in the
  Options menu and in the replay menu, with the input script's `close` command. A `SCRIPT ERROR`
  line in any log fails the check.

### tools/inspection.sh

`tools/inspection.sh [ID ...]` renders one picture per car with eight views of it. Then it opens
every picture in one Loupe window, where the arrow keys go from car to car. Run it only for
"inspection time".

- The top row has the front-right, front-left, rear-right and rear-left views at 45 degrees. The
  bottom row has the same four at 28 degrees off the nose or tail. The camera is 15 degrees up and
  1.45 bounding radii away (`VIEWS` in `game/gallery.gd`).
- By default it renders 20 cars. These always include MCMU, TERR and every high resolution H3D
  car. They also include four each of the original's packed cars, the game folder's 3SH cars and
  the `cars/` folder's 3SH cars. The rest are random.
- With car ids as arguments, it renders only those cars.
- `ALL=1`: every car. `COUNT=N`: N cars instead of 20.
- `JOBS`: the cars at once, default half the threads, at most `LOAD_MAX`.
- `INSPECTION_OUT`: the output folder, default `scratch/inspection`, with pictures `ID.png`.
- `INSPECTION_BIN`: the build, default `./build/linux/stunts`, for before and after comparisons.
- `INSPECTION_FLAGS`: extra game flags. `--cloud-random=5` fixes the clouds, so runs repeat.
- `INSPECTION_NO_VIEW=1`: does not open Loupe.

### tools/editor_compare/

These scripts run the track editor's scenarios (`scenarios.txt`) in the original under DOSBox and
in ours. Each side runs many scenarios at once on its own Xvfb displays, on the same schedule. The
docstring of `runner.py` lists the scenario steps.

- `runner.py calibrate` saves the screen signatures. Run it once, and again after DOSBox changes.
- `runner.py dosbox [--workers N] [--run NAME] [ID ...]` runs the scenarios in the original, in the
  DOSBox Staging Flatpak. With no ids, it runs all of them. `--workers` defaults to 8, or to
  `LOAD_MAX` when that is lower. `--run` defaults to `latest`.
- `runner.py godot [--workers N] [--run NAME] [ID ...]` runs the same in ours. `GODOT_BUILD` is the
  build, default `build/linux/stunts`, a debug build.
- `compare.py [RUN]` writes `scratch/editor_compare/out/RUN/index.html` and `report.txt`. The page
  sets the pictures side by side, with their differing pixels in red. A pair of pictures matches
  only when no pixel differs. Ours is the game's own 320x200 frame from the `menu_shot` input script
  command, as DOSBox's capture is. The report passes or fails each scenario. The page opens in the browser unless `NO_OPEN` is set.
- `gen_tracks.py DIR` writes the generated tracks that some scenarios need. `runner.py` runs it.
- The scripts need Xvfb, xdotool, xwd and ImageMagick. They never write to `STUNTS_DIR`: each
  scenario runs on a fresh copy. `HEADROOM` and `SETTLE` work as in `tools/headroom.sh`.
- Each Xvfb display and each DOSBox window is waited for until it is ready. A timeout stops the run
  with an error, and nothing starts again.

## Driving the game

### tools/input.sh

`tools/input.sh` drives a running debug build by keyboard and mouse through `--input-script`. The
commands are in [flags.md](flags.md).

- `tools/input.sh start [game flags ...]` launches the game on a fresh command file. The game's
  output goes to `$DIR/game.log`. The game needs `--data-dir=PATH` or `STUNTS_DIR`.
- `tools/input.sh send 'CMD' ['CMD' ...]` appends commands and waits until the game has run them.
  Then it prints what they wrote to `$DIR/commands.txt.log`: log text and errors.
- `tools/input.sh stop` sends `quit` and waits for the game to end.
- `DIR`: the folder of the command file, default `scratch/input`.
- `GAME`: the build, default `build/linux/stunts`.
- `TIMEOUT`: the seconds to wait for a `send`, default 120.

The script launches the game from this project's root. Relative paths, in the flags and in commands
such as `shot`, start there ([flags.md](flags.md#relative-paths)).

### tools/dosbox.sh

`tools/dosbox.sh [ARGS ...]` runs the original in the DOSBox Staging Flatpak with
`tools/dosbox/stunts.conf`. That file mounts `~/Downloads` as `C:`, sets 10000 cycles and runs
`STUNTS_K.EXE` in `C:\stunts`. The script passes its arguments on to DOSBox. `X11=1` runs it under
XWayland instead of Wayland.

## Generators

### tools/gen_bto.py

`tools/gen_bto.py RESTUNTS/src/restunts/asmorig` translates the original's routines into
`game/sim/bto_data.gd` for the interpreter, `game/sim/bto_vm.gd`. The output holds the whole data
segment at its real offsets.

- Every routine and the data segment come from the original listing, restunts' `asmorig/`.
- The AdLib driver is restunts' `AD15.DRV`. The MT-32 driver is the game folder's `MT15.DRV`, from
  `STUNTS_DIR`. `tools/drv_listing.py` disassembles both. `gen_bto.py` adds one instruction to
  the MT-32 driver's entry 21h, the older driver's reload of `es:bx`, so crash sounds are not muted.
- The code segment in the data image's far pointers is `CODE_SEG`, read from `game/sim/bto_vm.gd`.
  GDScript is the one source of the interpreter's constants. The C++ core receives them at load.
- `ALL_ERRORS=1`: lists every routine that does not translate, instead of stopping at the first.

### tools/gen_track_objects.py

`tools/gen_track_objects.py RESTUNTS/src/restunts/asmorig/dseg.asm game/sim/material_colors.gd >
game/sim/track_objects.gd` generates the track object table, with each element's low-detail shape
name, and the terrain table in `track_objects.gd`. It writes the material colours and patterns to
`material_colors.gd`.

### tools/gen_test_tracks.py

`tools/gen_test_tracks.py` writes test tracks into `tracks/`. Every element id (`all_items_N.trk`)
and every terrain id (`terrain_all.trk`) gets its own 3x3 cell. Then it writes `surfaces.trk`,
`ramp_s.trk`, `bridge.trk` and `corkscrew.trk`. `tools/track_table.py` reads the object table
from `game/sim/track_objects.gd` for this script, `gen_validation_tracks.py`, `render_check.sh` and
`run_tests.sh`. `tools/trk_file.py` holds the `.trk` layout that this script,
`gen_validation_tracks.py` and `editor_compare/gen_tracks.py` share.

### tools/gen_validation_tracks.py

`tools/gen_validation_tracks.py` writes the validation tracks `V01ROAD` to `V19SCENE` into
`tracks/validation/`. Together they place every element that the editor can place, and the
original can load them. It exits 1 when a track is not built. Run `game/tools/check_tracks.gd` after a
change to the script.

### tools/gallery.py

`python3 tools/gallery.py [--index-only] [DIR]` builds the review gallery in `DIR`, default
`gallery/`. It runs `./build/linux/stunts`, so run `./build.sh Linux` first. The gallery has
shapes, cars, the validation tracks and a few sequences. `DIR/index.html` lists every picture with
the view it shows. `--index-only` only rewrites the index. It exits 1 when the game fails, keeps a
picture ffmpeg cannot read and runs at most as many ffmpegs as the headroom leaves. It drops
pictures that are almost all ground and sky, with the colours the game wrote to `DIR/ground_sky.txt`.

## Headless tools (game/tools/)

Each tool runs headless from `game/`, with the game folder mounted at `/data/`:

```sh
podman run --rm -e STUNTS_DIR=/data/ -v PATH:/data:Z -v "$PWD":/work:Z -w /work/game docker.io/barichello/godot-ci:4.7.2 godot --headless --script res://tools/NAME.gd
```

Most of them also run as a job of `tools/run_tests.sh`. `STUNTS_DIR` is the original game folder,
with a trailing slash. Every tool extends `HeadlessTool`. Any engine or script error logged during
the run, but not a warning, makes the tool exit 1, even when its own verdict was a pass. Exit 2
means that a file could not be read.

### game/tools/check_core_names.gd

Fails when core code names a shipped plugin. Core is every script outside `game/plugins/` and
`game/tools/`. The check looks for each plugin's id and for the action ids it adds, such as
`boost.use`. An id without an underscore, such as `boost`, counts only in quotes or before `.` or
`:`, so a local variable named `boost` passes. Option keys are not checked, because names like
`steering` are common words. Prints each hit and `core names: N plugins, M hits`. No environment
variables. `run_tests.sh` runs it as `core_names`.

### game/tools/check_frame_waits.gd

Fails when a script waits for `process_frame` or `physics_frame` without `NextFrame.of`. A direct
wait lets a menu loop run after the window closes and the race is freed. The check skips
`game/tools/` and `game/next_frame.gd`. Prints each hit and `frame waits: N outside NextFrame.of`.
No environment variables. `run_tests.sh` runs it as `frame_waits`.

### game/tools/check_scripts.gd

Compiles every script of the project, which the export does not do. Parse and type errors show up
as `SCRIPT ERROR` lines. Prints `scripts: N loaded, M failed`. No environment variables.

### game/tools/check_tracks.gd

Runs the original's `track_setup` on every file in `tracks/validation/` and prints its verdict. The
game would refuse a track that does not print `ok`.

### game/tools/check_walls.gd

Places each element alone on an empty map. It probes a grid over the element's tiles through
`build_track_object` in BtoVm and prints the wall indexes found. Then it does the same for each
terrain id alone. At the end, it compares the indexes with the immediates that `build_track_object`
in `seg004.asm` writes to `wallindex`.

- `IDS=64,65`: only these elements, and no terrain pass. Default every element.
- `STEP`: the grid step in units, default 32.
- `HEIGHTS=0,60`: the probe heights, default 0.

### game/tools/plugin_docs.gd

Writes the generated pages of `docs/plugins/` from the code's tables: hooks, features, sim
routines, view entries, input actions, and the plugin API from the `##` comments of `StuntsPlugin`
and its group objects. Exits 1 when it cannot write a page.

- `OUT`: the folder to write to, default the project's `docs/plugins`.

### game/tools/replay_corpus.gd

Plays replays through `Race`. For each tick, it compares the player's and the opponent's positions
with the original's state dumps, and at the end the end values. Prints one line per replay: `ok`,
`DIFFERS` with the first differing tick, or `skipped` with the reason. `tools/replay_corpus.sh`
normally runs it.

- `RPLS`: the replays' zip.
- `BINS`: the dumps' zip, with `NNNN.BIN` for `NNNN.rpl`.
- `COUNT`: the first N replays in name order. Default all.
- `NAMES=0001,0002`: these replays instead, without the extension.
- `SHARD`, `SHARDS`: every SHARDS-th replay from SHARD, for parallel runs.
- `PLUGINS=path`: runs the plugin code paths with nothing registered. Default is vanilla.

### game/tools/sound_wav.gd

Checks the sound engine and drivers. It drives the COUN car on a track at full throttle from tick
20, with the original's sound running.

- `TRACK`: a file in `tracks/`. Default the game's `DEFAULT.TRK`.
- `TICKS`: the ticks to drive, default 200.
- `OUT`: writes what it plays to this WAV file.
- `PORTS`: writes every byte sent to the card to this file, one `sample port value` line each.
- `BACKEND=native|gd`: the machine that the sound runs in, default native. Both must write the
  same `PORTS` file.
- `CARD=ad|mt`: AdLib or MT-32, default ad.
- `CRASH=TICK`: crashes the car at that tick.
- `STEER=BITS`: adds these input bits from tick 60.
- `HIT=TICK`: a wall hit at that tick, and a hard landing 40 ticks later.
- `SONG=TITL|SLCT|VICT|OVER`: also plays that menu song from the start.

### game/tools/test_aero.gd

Runs the original's `setup_aero_trackdata` on the `simd` chunk of every original car, for the
player's table and the opponent's. Compares the 64 words with `CarData.aero_table`.
`run_tests.sh` runs it as `aero`.

### game/tools/test_bad_files.gd

Feeds truncated copies of the game's files, and random bytes, to the game's file readers: packed
files and resource archives, sidecars, settings and plugin manifests, plugin `.pck` and `.zip`
archives, high scores, replays, tracks, fonts, sprites, shapes, the windscreen crack, the sound
drivers and `Inflate`. An MT-32 card with a damaged driver, and one with no ROMs, must fall back to
the AdLib. Each case must return without an error within 10 s. The sound engine's cases get 30 s, and two packed-file stress cases get 1 s. The parser must refuse a broken sidecar
line. The tool prints each case before it runs, except the timed stress cases, so after a hang the
last case printed is the one that hung.

- `CASES`: the random buffers per reader, default 200.
- `SEED`: the random seed, default 1.

### game/tools/test_attacks.gd

Builds hostile files in a temporary folder and checks that the game refuses each one with a
message and no error. The files are plugin manifests and archives, packed game files and
sidecars too big to read, symbolic links where the game saves, oversized sound files, a driver
stuck in a loop, and a recording that sets output flags. It also plays songs on both sound
machines and checks that they write the same card ports, and that a song's fade ends by the frame
clock. A hostile input that both tests use runs in `test_bad_files.gd` only, and its builders are
in `game/tools/hostile_files.gd`.

### game/tools/car_state_bridge.gd

`CarStateBridge` is not a test. It writes the port car's pose, wheel and track guide fields into a
`CARSTATE` of the translated routines' memory. The camera, guide, physics and opponent tests share
it.

### game/tools/test_camera_diff.gd

Runs the original's camera code beside `CameraRig` on a scripted drive on `DEFAULT.TRK`, and
compares them tick by tick. The original's code is `sub_2298C`, and the camera part of
`update_frame` for modes 1 to 3.

### game/tools/test_guide_diff.gd

Compares `TrackGuide.tail` with the tail of the original's `player_op`, tick by tick. The drives
are a scripted drive, an autopilot that does laps, the autopilot from the start with the heading
reversed, and random drives. On `DEFAULT.TRK`, every case must come up. On other tracks, the tool
only reports a missing case.

- `TRACK`: a file in `tracks/`. Default the game's `DEFAULT.TRK`.
- `RANDOM`: the number of random drives, default 40.
- `SHOW`: the differences printed, default 10.
- `DEBUG=1`: prints the autopilot's progress and crashes.

### game/tools/test_leaks.gd

Runs the same race and the 3D intro's drive several times, and loads the files afresh each round.
Fails when the engine's object count after the last round is above the count after the second.

- `ROUNDS`: the rounds, default 6, at least 3.
- `TICKS`: the ticks of each race and intro, default 600.
- `OPP`: the opponent driver, default 1, or 0 for none.

### game/tools/test_opponent_diff.gd

Compares `CarSim.opponent_op` with the original's `opponent_op` after every tick. Each driver runs
twice. In the first drive, the player chases the opponent. In the second, the opponent races alone
while the player waits at the start.

- `TRACK`: a file in `tracks/`. Default the game's `DEFAULT.TRK`.
- `MODE=chase|alone`: one drive only. Default both. `MODE=intro` runs the 3D intro's drive instead.
- `OPP=1,2`: these drivers. Default all.
- `TICKS`: the ticks per drive, default 3000.
- `FROM=N`: compares from tick N on. Before that tick only the port runs, which is much faster.
- `NEED="near 1,contact"`: cases that the run must reach, or it fails. The cases are the names in
  the `cases` line. Without `NEED` the run only lists the cases that never came up.
- `SHOW`: the differences printed, default 10.
- `FPS`: the race's frames per second, default 20.
- `RPL=FILE`: a replay's drive instead, as a path or a name in the game folder. It compares the
  player's `update_car_speed`, `upd_statef20_from_steer_input` and `update_grip`.

### game/tools/test_physics_diff.gd

Compares the wheel move and the object hits of CarSim with the original's `update_player_state`
after every tick. The default is a scripted drive from the start line. The environment variables
below choose other drives.

- `TRACK`: a file in `tracks/`. Default the game's `DEFAULT.TRK`.
- `SCRIPT="ticks:input,..."`: the scripted drive's inputs. Bits: 1 accelerate, 2 brake, 4 right,
  8 left.
- `SHOW`: the differences printed in full, default 10.
- `OPP=N`: driver N races too, in the same car, so the tool compares the car-car collision. The
  player chases the opponent for `TICKS` ticks, default 3000.
- `RPL=FILE`: a replay's drive, as a path or a name in the game folder. `FROM=N` compares only from
  tick N on.
- `RANDOM=TICKS`: random throttle, brake and steering from the start line. `SEED` sets the seed,
  default 1.
- `EXTRA=1`: drives into the start gate posts, every warning sign and the map edges. `ONLY=TEXT`
  limits these drives to labels that contain TEXT. `VERBOSE=1` prints the end of every drive.
- `ELEMENTS=all|64,65`: each element alone on an empty map, driven into from four directions. The
  options are `QUARTERS=0,2` for the directions, `LANES` for the sideways offsets in units, and
  `SPEED` in mph, default 60. The default `LANES` is `0,-150,150,-300,300,-450,450`.
- `TERRAIN=all|N`: the same for terrain ids, each under every item in `TERRAIN_ITEMS`, default
  `0,4,5`.

### game/tools/test_plugins.gd

Tests the plugin API through a test plugin: each call, its refusals, and switch-off. Once the
plugin is off, nothing in the host, the registries or the game may still hold its id or its object.
It also switches each example in `docs/plugin_examples/` on and off. When `STUNTS_DIR` has a game
folder, it is open for all of them. No other environment variables.

### game/tools/test_shipped_plugins.gd

Switches each of the game's own plugins off, on and off again, then runs the cases that need one.
Exits 2 when no plugin is found. When `STUNTS_DIR` has a game folder, it is open for all of them.

- `ONLY_PLUGINS=minimap,path_indicator`: only these plugins, and only the cases whose plugins are
  all named.
  `run_tests.sh` does not pass it into its container, so run the tool with the headless command.

### game/tools/test_vm.gd

Checks BtoVm itself. It tests the instructions in its case list and every conditional jump against
the 8086 rules, checks the opcode numbers against `BtoData.OPS`, and tests
the native maths helpers against the original's code. It also scans the program for jumps on flags
that the VM does not model.

- `VM=native`: runs the instruction and jump checks in the C++ interpreter, compares its
  natives with those of BtoVm, and compares track probes through BtoVm and NativeTrack.
