# Stunts Improved

Faithful Linux/Windows reimplementation of Stunts (4D Sports Driving) in Godot 4.4, loading the original's data files at runtime from a user-supplied folder (never bundled). `PROGRESS.md` is the feature list; `docs/formats.md` the file formats. Every script's header comment says what it is, which original routine it ports and its env vars or flags.

## Rules
- Above all: replies are at most three sentences, no run-ons; otherwise reply only "It's complicated". Answer a question and stop; act only when told.
- Port the original's routine from `reference/restunts/src/restunts/asmorig/` with its exact numbers; never the restunts C (it has errors) or Chocolate Stunts, never a value tuned to a screenshot. Screenshots only show which routine is wrong. Flag any deviation when made and list it below.
- Allowed deviations: full monitor resolution, no pixelated look, no detail settings (compared against the original's highest detail).
- Simulation: no scene-tree dependencies, fixed rate. Screens and features stay swappable (registry, plain-data config) for later plugins; no enhanced assets.
- Checks: default none. When needed, the shortest path (one `ONLY=` job, one drive from one tick with `MODE`/`FROM`, a car placed by hand), only the area's own checks, one fix round, then ask. Never run `tools/run_tests.sh full` or a full render set. Diff tests only for invisible logic (physics, guide, camera); drawing is compared with the user's screenshots. New tools: state cost and what they catch, wait for a yes. Say the checks in one line at the start.
- A change the game runs: `check_scripts.gd` and the build log (`SCRIPT ERROR|Parse Error`); mention them only on an error.
- Run the milestone's core check first and stop if it fails. Define a milestone before starting and don't stop mid-way. Look at screenshots, never assume; compare side by side with the reference, ignoring Chocolate's horizon, clouds and replay-name label.
- Git: sessions start by checking out main. Each feature: `git worktree add -b <f> scratch/<f> main` (build its native library: copy `native/third_party`, run `native/build.sh`). Never commit on main; small commits; `Risk: may change behaviour (why)` where it applies. Commit messages end with exactly `this code is AI slop not fit for human consumption`, never Co-Authored-By.
- Running the game: `--window=1920x1440`. Never say whether a launched window is open, and say nothing when it exits. Never kill processes you didn't start. "record" means launch with `--record=FILE` for the user to drive. Delete recordings and captures once their issue is fixed.
- Input testing: never DOSBox and the port at once; one behaviour per fresh run; a shot after each step.
- Handoff prompts go in the reply, never in files; clipboard only after review.
- Change nothing outside this folder without asking. Controls work with arrow keys only (Colemak).
- Keep PROGRESS.md (features with short entries) and this file (current facts, rules, commands; no history) current in the same step as each change.

## Commands
- Build: `./build.sh [Linux|Windows]` (podman `docker.io/barichello/godot-ci:4.4`; no local Godot); `native/build.sh` builds `game/bin/` (needed for sound and `vm_native`; without it the game is silent).
- Run: `./build/linux/stunts -- --data-dir=PATH --window=1920x1440`; flags in `game/view/launch_flags.gd`.
- Headless: `podman run --rm -e STUNTS_DIR=/data/ -v PATH:/data:Z -v "$PWD":/work:Z -w /work/game docker.io/barichello/godot-ci:4.4 godot --headless --script res://tools/NAME.gd` (trailing slash needed; `--import` once for new class names).
- Tests: `ONLY=<regex> tools/run_tests.sh`. Diff tests (kept at 0): `test_physics_diff`, `test_camera_diff`, `test_guide_diff` (V01ROAD), `test_opponent_diff` (`RPL=`: NICE.rpl and DEFAULT.RPL at 0), `test_aero`. `test_vm` after changing `bto_vm.gd`, `mat14.gd` or `gen_bto.py`, with `VM=native` after changing `bto_core.cpp`. `tools/replay_corpus.sh` checks replays against the original's state dumps.
- Pictures: `ONLY=<regex> tools/render_check.sh BUILD OUTDIR`, `tools/compare_pictures.sh A B`. `tools/inspection.sh` only when the user says "inspection time": run it from the project root with setsid, output to `scratch/inspection.log`; it opens its pictures in Loupe.
- Other: `tools/input.sh` (scripted input), `tools/dosbox.sh` (the original), `tools/gen_bto.py` / `tools/gen_track_objects.py` (regenerate `game/sim/bto_data.gd` / `track_objects.gd`), `tools/gen_test_tracks.py`, `tools/gen_validation_tracks.py`.

## Facts that bite
- `reference/restunts/` is read-only; some asm files hold binary, so use `grep -a`. The user's reference frames are Chocolate Stunts (`scratch/chocolate/repo`) output.
- Coordinates: the simulation keeps the original's left-handed world (+Z north); everything drawn converts to (x, y, -z), element rotation `-TAU * rot / 1024`, car `Y(-heading) X(pitch) Z(-roll)`. Item and terrain rows run in opposite directions.
- `BtoVm` runs translated original code; read `vm.mem` only after `sync()`. Its state variables are zero unless set. A `bto_vm.gd` instruction change needs the same one in `native/src/bto_core.cpp`.
- Two renderers, never mixed: `TrackMesh` (track) and `ShapeMesh` (cars, truck, debris; Chocolate's rules: plain depth test, special rules only for decals and wheel parts, no per-shape tweaks). A change to one leaves the other's pictures identical.
- `Debug.ENABLED` gates every debug feature.
- Extra cars: four files per car in `cars/` (MCMU, TERR, zakstunts) or the game folder; the game folder wins.
- DEVIATIONS: the dithering is drawn as a full-resolution hatch; lines are height/864 thick at every distance; the car menu lists every car (no 32-car limit).
- Missing so far: the track editor, the 3D intro and credits, the options' input device and graphic level, sound on Windows and on cards other than AdLib.
