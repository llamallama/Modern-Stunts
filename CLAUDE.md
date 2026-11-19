# Stunts Improved

Faithful reimplementation of Stunts in Godot 4.7, loading the original's files from a user-supplied folder (never bundled). `PROGRESS.md`: feature list. `docs/formats.md`: file formats. Each script's header says what it ports and its flags or env vars.

## Rules
- Above all: replies are at most three sentences, no run-ons; otherwise only "It's complicated". Answer questions and stop; act only when told.
- Port the routine from `reference/restunts/src/restunts/asmorig/` (read-only; `grep -a`) with its exact numbers. Never use the restunts C, Chocolate Stunts or values tuned to screenshots. The game is feature complete and new work is greenfield: flag and list a deviation below only when a change alters vanilla core gameplay.
- Checks: none by default. When needed, take the shortest path (one `ONLY=` job, one tick with `FROM`, a car placed by hand), run only this area's checks, one fix round, then ask. No full test or render runs. No new tools without a yes. Every tool that runs jobs in parallel sources `tools/headroom.sh` (`runner.py` mirrors it), so all of them together leave HEADROOM threads free.
- Run the core check first; stop if it fails. Look at screenshots before judging them, side by side with the reference (ignore Chocolate's horizon, clouds and replay label).
- Git: start sessions on main. Feature work goes in `git worktree add -b <f> scratch/<f> main`, never committed on main; on merge, delete its worktree and branch (unless it has uncommitted changes). Commit messages end with exactly `this code is AI slop not fit for human consumption`, never Co-Authored-By.
- The game: launch with `--window=1920x1440`; never comment on whether its window is open or has closed; never kill processes you didn't start. "record" means launch with `--record=FILE`. Delete captures once their issue is fixed.
- Change nothing outside this folder without asking. Controls work with arrow keys only in vanilla; plugin actions are added on top. The simulation stays fixed-rate with no scene tree. Screens stay swappable for later plugins.
- Keep PROGRESS.md and this file current, in the same step, with no history.

## Commands
- `./build.sh Linux` (podman, no local Godot): a debug export, with `Debug.ENABLED`; `RELEASE=1` makes a release one in `build/release/`; `native/build.sh` builds `game/bin/` (sound, `vm_native`).
- `./build/linux/stunts -- --data-dir=PATH --window=1920x1440`; flags in `game/view/launch_flags.gd`.
- Headless: `podman run --rm -e STUNTS_DIR=/data/ -v PATH:/data:Z -v "$PWD":/work:Z -w /work/game docker.io/barichello/godot-ci:4.7.2 godot --headless --script res://tools/NAME.gd`.
- `ONLY=<regex> tools/run_tests.sh`; `ONLY=<regex> tools/render_check.sh BUILD OUTDIR`; `tools/inspection.sh` only when the user says "inspection time".
- `tools/editor_compare/runner.py calibrate` (once), `runner.py dosbox|godot --run NAME [ID ...]`, then `compare.py NAME`: the track editor's scenarios (`scenarios.txt`) in the original (DOSBox Staging Flatpak) and in ours (a debug build), each on its own Xvfb displays; `scratch/editor_compare/out/NAME/index.html` sets them side by side (opened in the browser; `NO_OPEN=1` not), `report.txt` passes or fails each.
- `check_scripts.gd` and the build log catch script errors that the export hides; mention them only on an error.

## Facts that bite
- The simulation keeps the original's left-handed world; everything drawn converts to (x, y, -z). Item and terrain rows run in opposite directions.
- `BtoVm` runs translated asm; call `sync()` before reading `vm.mem`. An instruction change in `bto_vm.gd` needs the same change in `native/src/bto_core.cpp`.
- `TrackMesh` (track) and `ShapeMesh` (cars, Chocolate's depth rules, no per-shape tweaks) are never mixed; a change to one leaves the other's pictures identical.
- DEVIATIONS: full resolution with no pixelation and no detail settings; the Options menu's Graphics greyed, its Controls opening the game's Controls pages (`ControlsMenu`: every action's keys, plugins' entries such as the controller plugin's; no plugin has a key setting) in place of the keyboard / joystick / mouse choice, and Display Options' graphic levels greyed; the Options menu's Sound card button (after Sound effects) switching between the AdLib and the MT-32 live, greyed on AdLib without MT-32 ROMs (the original picks the card only at launch); dithering drawn as a full-resolution hatch; lines height/864 thick; the car menu has no 32-car limit; the intro car's back lights after a race are always 0x2E (braking not tracked); a song stop's fade waits at most 3 s of frames; the track editor reads row offset 0 for a row past trackrows / terrainrows (malformed tracks only); the 1991 MT15.DRV's instrument routine checks the instrument's volume byte, as the earlier driver does, instead of its own code (`tools/gen_bto.py`), so the wall hit, landing and crash sound on the MT-32.
- What the original reads without having written it (stack leftovers, `td01[-1]`, `sped` past its table) is rebuilt from Chocolate's reconstructions, the user's choice: `RaceState.residue_*`, `LegacyLayout`, `PackLayout`.
- MT-32: `tools/gen_bto.py` translates `MT15.DRV` from `STUNTS_DIR` (a later version than restunts'); Munt (`native/third_party/munt`) needs the ROMs in `roms/` in the project root or beside the executable (git-ignored).
- Sim plugins: a race's `plugins` (SimPlugins) is null unless one registered something (`SimRegistry.for_race`); every plugin path checks it, so with none the race is the original's. Wire a routine as `update_car_speed` is (CarSim call site, `SimPlugins` var, `wired` in `SimRegistry`).
- Plugins switch live (`PluginHost.switch`): every registry entry records its owner (given, else `PluginHost.acting`), and a new registry needs its `remove_owner` called from `PluginHost._unload`; the menus' plain tables are diffed per plugin (`MenuChanges`).
- Track plugin pieces: the `.TRK` holds each piece's original stand-in, a `.TRX` beside it the pieces (`Track`, `TrackRegistry`); a race's `PieceMap` is null without them, and the asm always runs on the stand-in. Their plugins' race options are in the `.TRX` and the `.RPX` as sim plugins' are (`PluginHost.option_values_of`, `race_option_problem`).
- Godot 4.7 reads a relative path from res:// (the executable's folder), so path flags are made absolute from PWD (`LaunchFlags.PATH_FLAGS`), and its Movie Maker records at `project.godot`'s window size override (1920x1440) whatever the window, so another size needs an `override.cfg` beside the executable (`render_check.sh` writes one for its replay).
- `tools/replay_corpus.sh` ([`COUNT=`|`NAMES=`]): Chocolate's 6907 replays against the original's per-tick state dumps (`scratch/oracles/BINs.zip`, downloaded when missing); all must match.
