# Stunts Improved

`PROGRESS.md` is the feature list. `docs/formats.md` holds the verified file formats.

Linux and Windows desktop reimplementation of Stunts (4D Sports Driving) in Godot 4.4, using the original game's data files. Later goals: split-screen multiplayer, new track obstacles, MT-32 sound (via Munt as a GDExtension, user-supplied ROMs). The restunts license was declared irrelevant by the user, so porting its code directly is fine.

## Rules from the user
- Takes priority over everything: every reply is at most three sentences, no run-ons; if it cannot fit, reply only "It's complicated".
- Change nothing outside this project folder without asking first (the one exception so far: the podman image pull).
- Keep the simulation free of scene-tree dependencies and stepped at a fixed rate, so split-screen and new obstacles are cheap later.
- Original game files are loaded at runtime from a user-supplied directory, never bundled in exports.
- This needs to be a fully faithful reproduction for this initial version, so don't deviate from the reference source code.
- Exceptions to faithfulness: the game renders at the monitor's full resolution, with no pixelated look, and has no graphics detail settings. It is compared against the original at its highest detail setting.
- Default is no test; test only when the change can break something a test would see. When one is needed, take the shortest path: one `ONLY=` job, one drive from one tick (`MODE`, `FROM`), the car placed by hand. Never run `tools/run_tests.sh full`, a full render set, or whole drives through the emulator on your own; suggest one only when a change seems to need it. Say in one line at the start which checks a task will use.
- Use only the checks of the area being worked on; never run or report another area's checks.
- Every check gets one fix round; past that (test tuning, coverage chasing, bugs in test tooling), ask. A new tool or harness: state its cost and what it catches that existing checks don't, and wait for a yes.
- Differential tests against the original's asm only for ported logic whose errors are invisible (physics, guide, camera), with the existing harnesses. Drawing code is checked against the user's real-game screenshots.
- Look at the output after any placement or shape change; what is wrong only shows in screenshots. Look at screenshots, never assume what they show.
- Do not kill processes I did not start (the user's open game window).
- Do not stop mid-milestone; define the milestone first and say what it is before starting.
- Every new feature gets its own branch from main in its own worktree (`git worktree add -b <feature> scratch/<feature> main`; it needs the native library built for its code: copy `native/third_party`, run `native/build.sh`); never commit on main. Commit small; mark a commit that may change behaviour with a line `Risk: may change behaviour (why)`.
- Controls must work with arrow keys only (Colemak layout; no WASD).
- Keep PROGRESS.md and this file current in the same step as each change, before reporting it done. PROGRESS.md is only the feature list (features with short entries under each); this file holds current facts, rules and commands only: no history, no skipped or dropped ideas.

## Sources
- `reference/restunts/` is a clone of github.com/4d-stunts/restunts (read-only, never a data dir). The reference for game logic is the assembly in `src/restunts/asmorig/`, not the restunts C (it has errors, e.g. `vector_op_unk`'s shift, `CarWheelShape`, `mat_multiply`) and never Chocolate Stunts. Formats: `src/resfile/`, `src/restunts/c/fileio.c` (decompression), `src/restunts/asm/dseg.asm` (data tables), `docs/`. Some asm files hold binary bytes: use `grep -a` (seg012.asm has the 2D routines).
- Chocolate Stunts clone: `scratch/chocolate/repo` (github.com/CommonLoon102/restunts-bb11, git-ignored). The user's comparison frames are Chocolate Stunts (HyperVision) output; the car renderer follows it (see Rendering). The Tesla Roadster Rocket is its extra car TERR.

## Layout
Every script starts with a comment saying what it is and which original routines it ports; read that before the code.
- `game/` Godot project: `main.gd` (`Game`) runs the menus and a `TrackView` race between them, with one `Sound` for both; `menu/` the menus; `sim/` parsing and simulation; `track_view.gd` the game scene (drive loop, flags, input dispatch); `view/` one helper per part of the picture; `tools/` headless scripts.
- `game/debug.gd`: `Debug.ENABLED` switches off development-only features for the final version (free camera, debug flags). Put any new debug feature behind it.
- `build.sh [Linux|Windows ...]` exports from podman image `docker.io/barichello/godot-ci:4.4` into `build/`. No local Godot install exists or is needed.
- `native/`: the GDExtension (`Opl2`, `NativeTrack`, `NativeSound`; BtoVm's interpreter in C++, instruction for instruction). Its program comes from `game/sim/native_program.gd` at startup, so a gen_bto change needs no native rebuild; a change to `bto_vm.gd`'s instructions needs the same one in `bto_core.cpp`. `native/build.sh` builds `game/bin/libstunts_native.linux.x86_64.so` in podman image `localhost/stunts-native`; `build.sh` runs it for Linux. Without the library (Windows) the game runs silent and build_track_object runs in BtoVm.
- Generators: `tools/gen_track_objects.py <dseg.asm>` regenerates `game/sim/track_objects.gd`; `tools/gen_bto.py <restunts>/src/restunts/asm` regenerates `game/sim/bto_data.gd`.
- Menus: `Menus.screens` maps an id to a function making an object with `run(config)`, so a future plugin can wrap or replace one screen; `config` is plain data (gameconfig's fields). The mouse pointer is an overlay above everything.
- Extra cars: a car's four files (`CAR<id>.RES`, `ST<id>.P3S` or `.3SH`, `STDA<id>.PVS` or `.VSH`, `STDB<id>.PVS` or `.VSH`) in `cars/` beside the executable or in the project root (git-ignored; holds MCMU, TERR and the zakstunts collection), or in the game folder; `--car=ID` picks one. The game folder's original cars win over a custom one with the same id. An `ST<id>.H3D` file replaces the 3SH `car1`.

## Run
- `./build/linux/stunts -- --data-dir=PATH` (or env `STUNTS_DIR`; no default). With no flags but `--data-dir` and `--window` it starts at the title and menus; any other flag starts the race directly.
- Drive keys: Up accelerate, Down brake, Left/Right steer, Space shift up, Enter shift down, Backspace restart, C cycles cameras, F1-F4 pick one, D dashboard, T follows the opponent, Esc ends the drive and shows the replay panel (Esc again: Replay Menu), F free camera (debug: arrows fly and turn, Shift strafe, Ctrl faster, A/S roll, W/R tilt, Z/C up/down, mouse looks).
- Flags go after `--` as `--name=value`: `--track=PATH` (default `DEFAULT.TRK` in the data dir), `--window=WxH` (otherwise maximized), `--car=ID`.
- Debug flags:
  - `--opponent=N` (driver N from `OPPn.PRE`/`.RES`), `--opp-car=ID` (default the player's car).
  - `--free`, `--labels` (hex id and shape name over every element, `T..` for terrain), `--camera=N`, `--dash=0`, `--no-intro`, `--cloud-random=N`, `--near=N`.
  - `--place=tile_x,tile_row,heading_degrees` (start there at once; 0 = north, positive turns left).
  - `--input=BITS --drive-shots=T1,T2,... --out=DIR` (fixed input, pictures at those ticks); `--crash-at=TICK` (`--crash-kind=2` for water).
  - `--cams="tile_x,height,tile_row,yaw,pitch[,roll];..." --out=DIR` (one `cam_NN.png` per camera; height in world units, a tile is 10.24, use 1-4 near the ground; tile_row is the item file row; pitch -1.5708 looks straight down); `--sequence=DIR` (16 frames orbiting the default track's hill plus `sheet.png`).
  - `--soundboard` (the race's sounds and the menus' songs outside the game; with `--track`, `--car`).
  - `--rpl=FILE` (with the menus: that replay as Load Replay plays it); `--rpl-play` plays it from its start at once.
  - `--record=FILE` writes a session's keys per tick; `--replay=FILE` plays it back with its flags. A capture: `./build/linux/stunts --write-movie scratch/x.avi --fixed-fps 60 -- --replay=scratch/x.txt` (3 frames per tick; large, delete it after cutting frames with ffmpeg).
  - `--input-script=FILE` runs keyboard and mouse commands from FILE as lines are added (commands in `game/input_script.gd`). Drive it with `tools/input.sh start [flags]` / `send 'CMD' ...` / `stop`, e.g. `tools/input.sh start --window=1920x1440 && tools/input.sh send 'wait 1500' 'key Enter' 'shot scratch/input/a.png'`.
- Test tracks: `python3 tools/gen_test_tracks.py` writes `tracks/all_items_1..3.trk` (every element id, one per 3x3-tile cell, reading order from the north-west), `tracks/terrain_all.trk` (terrain ids 1-18) and `tracks/corkscrew.trk`. `tracks/surfaces.trk`, `bridge.trk`, `ramp_s.trk` start on a north-facing start line. `python3 tools/gen_validation_tracks.py` writes `tracks/validation/V01ROAD.TRK` ... `V19SCENE.TRK`. DEFAULT.TRK: start line at item col 7, row 5, facing north, road north along col 7.

## Tests and tools
Each tool's env vars are in its header comment.
- Headless scripts: `podman run --rm -e STUNTS_DIR=/data/ -v PATH:/data:Z -v "$PWD":/work:Z -w /work/game docker.io/barichello/godot-ci:4.4 godot --headless --script res://tools/NAME.gd`. `STUNTS_DIR` needs the trailing slash; a fresh container needs `godot --headless --import` once for new class names.
- `tools/run_tests.sh` (about 7 minutes) runs all headless checks in one container; `ONLY=<regex>` runs the jobs whose names match (e.g. `ONLY="physics_default|camera"`, under 30 seconds). `full` takes hours. A new worktree needs `game/bin` for `vm_native`.
- Differential tests (the original's routines in `BtoVm` against the port, tick by tick, each tick from the port's state), kept at 0 differences: `test_physics_diff.gd` (`OPP=N` adds car-car collisions), `test_camera_diff.gd`, `test_guide_diff.gd` (V01ROAD), `test_opponent_diff.gd` (`MODE`, `FROM`; `RPL=FILE`: NICE.rpl and DEFAULT.RPL must stay at 0), `test_aero.gd`. `RPL=FILE` runs a replay file's drive.
- `tools/replay_corpus.sh`: Chocolate Stunts' 6907 replays against the original's per-tick state dumps (downloaded into the main checkout's `scratch/oracles/`, 1.35 GB, never unpacked); about 3 s a replay; `COUNT` or `NAMES`; results in `scratch/replay_corpus/`.
- `test_vm.gd` after any change to `bto_vm.gd`, `mat14.gd` or `tools/gen_bto.py`; with `VM=native` after any change to `native/src/bto_core.cpp`. `test_mat14.gd`: fixed point matrices. `check_tracks.gd`: the original's track_setup on the validation tracks.
- `check_scripts.gd` reports parse and type errors, which the export never shows; it misses unknown members on typed references.
- `game/tools/sound_wav.gd` writes a WAV of a drive with the sound running (`BACKEND=native|gd` must give byte-identical files); view it with `ffmpeg -i X.wav -lavfi showspectrumpic=s=1200x600:scale=log:stop=3000 X.png`.
- `tools/dosbox.sh`: the original in the DOSBox Staging Flatpak (`X11=1` under XWayland).
- Pictures: `tools/render_check.sh BUILD OUTDIR` renders a fixed set (`ONLY=<regex>`); `tools/compare_pictures.sh A B` compares two sets pixel by pixel; a baseline is a copy of `build/linux/stunts` from before the change.
- `tools/inspection.sh`, only when the user says "inspection time" (if a change needs it, pause and ask): run it from the project root in the background (setsid, output to `scratch/inspection.log`), nothing else first; eight views each of a random 20 cars (always MCMU and TERR) in `scratch/inspection/<ID>.png`, opened in one Loupe window. Run `./build.sh Linux` first if the build is stale.
- Old commits for bisecting: `git worktree add scratch/bisect/wt_<hash> <hash>` plus the podman export.

## Simulation (game/sim/)
- `BtoVm` runs original routines translated from the asm by `tools/gen_bto.py`, with the data segment at its real offsets. With the native library, build_track_object runs in C++ on a copy of `mem`; code reading `vm.mem` directly calls `sync()` first. The VM's state variables are zero unless set, so check any `state.` read a newly ported routine makes.
- Coordinates: the simulation stays in the original's left-handed world (+X east, +Y up, +Z north, `position.z` = Z - 30720); everything drawn converts to Godot's right-handed one (x, y, -z; element rotation `-TAU * rot / 1024` about Y; car `Y(-heading) X(pitch) Z(-roll)`). Skipping this mirrors the whole game. Item and terrain rows run in opposite directions (see `docs/formats.md`).
- Tools drive a car through `Race.place` + `Race.step`; a replay steps with `Race.step_replay`. `RaceState.fps` (20, or a replay's 10) is read by every tick-rate branch.
- Swap a `SoundBackend` while running: `SoundPlayer.stop()`, set `Race.sound`, `begin_race`, `SoundPlayer.build()`.
- Known gaps: the options' input device and graphic level, the track editor, the 3D intro and credits, the sound of the other cards and on Windows.

## Rendering
- Two renderers, never mix them: `TrackMesh` builds every track shape, line, sign and cloud; `ShapeMesh` is only for cars, the truck, car debris and colors and follows Chocolate Stunts. A change to one must leave the other's renders identical: track renders from `--cams` on `tracks/all_items_1..3.trk` and `corkscrew.trk` (compare image sizes first); car pictures from `tools/inspection.sh`.
- Car depth rules (Chocolate's HyperVision, without its shadow): plain GPU depth test, no submission order or ranks; only attached decals and wheel parts one rank apart have special rules. Do not add per-car or per-shape tolerances, thresholds or pushes: if a shape looks wrong, find the Chocolate rule it breaks.
- DEVIATIONS (user's choices): dithered materials are Chocolate's full-resolution pixel hatch, not the original's 320x200 pattern; lines are height / 864 thick at every distance; the car menu lists every car of the game folder and the custom car folders, no 32-car limit.
- No 3D ground plane: the ground and sky are the horizon backdrop (`Horizon`, `SkyView`). Sky and ground colors are materials 17 and 16 for every skybox.
- 2D overlays (`Hud`, menus) are drawn in the original's 320x200 pixels, one pixel vh/240 wide and vh/200 tall, centred.
