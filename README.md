# Stunts Improved

A faithful reimplementation of **Stunts** (Distinctive Software / Broderbund, 1990) in Godot 4.7. The physics, opponents, menus, track editor and sound are ported routine by routine from the original's disassembly, so races and replays play out exactly as in DOS. It loads the original's files from a folder you supply; no game data is bundled.

## What it adds

- **Full resolution.** No pixelation and no detail levels; the cars are drawn with Chocolate Stunts' render rules.
- **Sharper pictures.** Chocolate Stunts' AI upscaled menu backgrounds, opponent portraits and horizons. The horizon stays in view at any tilt.
- **Live sound card switch.** AdLib (emulated YM3812) and MT-32 (Munt, with your own ROMs) can be swapped from the Options menu.
- **Game controllers.** PS4/PS5, Xbox, Switch Pro and Switch 2 Pro pads work out of the box, with rumble.
- **Rebindable controls.** Options → Controls has a page per player listing every action, including plugins' actions, with its keys and controller buttons side by side.
- **Full screen toggle.** Options → Graphics or F11 (rebindable) switches between full screen and a window.
- **Settings that stick.** Music, sound, sound card, window mode and bindings are saved in `user://settings.cfg`.
- **No 32-car limit.** The car menu also lists custom cars from `cars/` (3SH, H3D).
- **Plugins.** They can add menus, views, cameras, sounds, cars, physics hooks and track pieces, and can be switched on or off live under Options → Plugins. Tracks and replays that use plugins get `.TRX` / `.RPX` sidecars, so the original can still open them. Plugins shipped with the game:
  - **Wide dashboard**: fills the window's sides beside the cockpit, set from the in-race Display Options (on by default).
  - **Boost**: stunts fill a meter, and Shift or Circle spends it with a shaking, blurred view and a rumble (off by default).
  - **Analog steering**: the wheel follows the stick (off by default).
  - **Split screen**: pick Player 2 on the opponent menu to race a friend side by side, on the keyboard (I J K L) or a second controller (off by default).
  - **Quiet intro**: silences the stuck high note in the title song on the MT-32 (off by default).

Writing your own plugin: see the guide in `docs/plugins/`, the sample in `docs/plugin_sample/` and the examples in `docs/plugin_examples/`. The full feature list is in `PROGRESS.md`, and the file formats are in `docs/formats.md`.

## Build

You need podman. No local Godot install is required.

```sh
./build.sh Linux            # debug export → build/linux/stunts (includes the native library)
RELEASE=1 ./build.sh Linux  # release export → build/release/linux/stunts
native/build.sh             # only the native library (sound, C++ interpreter) → game/bin/
```

Debug exports include the debug flags and keys; release exports leave them out. Windows exports build too, but without the native library, so they have no AdLib or MT-32 sound and use a slower interpreter.

## Run

```sh
./build/linux/stunts -- --data-dir=/path/to/stunts --window=1920x1440
```

`--data-dir` can also be given as the `STUNTS_DIR` environment variable. Add `--sound=mt` for the MT-32; it needs its ROMs in `roms/` (in the project root or beside the executable). Plugins go in `plugins/` beside the executable or in `user://plugins/`. All flags are listed in `docs/flags.md`.

The controls are the original's: the arrow keys drive, and C cycles the camera.

## Debugging (debug builds)

- **Free camera** with F, **car reset** with Backspace.
- `--place=x,row,deg`, `--camera=N`, `--opponent=N`, `--labels` (element ids over the track), `--soundboard` (every sound on demand).
- **Pictures:** `--cams="x,h,row,yaw,pitch;..." --out=DIR` for fixed views, and `--drive-shots=T1,T2 --input=BITS --out=DIR` for frames from a scripted drive.
- **Recording:** `--record=FILE` saves a session's keys per tick, and `--replay=FILE` plays it back.
- **Scripted input:** `tools/input.sh start|send|stop` drives a running game by keyboard and mouse and takes screenshots (commands are in `docs/flags.md`).

## Tests and regression checks

All checks run headless in the Godot container against the original's game folder (`STUNTS_DIR`, default `~/Downloads/stunts`). The parallel ones leave `HEADROOM` threads free between them (default a quarter of the machine's threads).

| Command | What it checks |
|---|---|
| `ONLY=<regex> tools/run_tests.sh [full]` | Physics, camera, opponents, interpreter and tracks against the original's code, plus the plugin checks. The default run takes minutes; `full` takes hours. Every tool is described in `docs/tools.md`. |
| `tools/replay_corpus.sh` (`COUNT=`, `NAMES=`) | 6907 Chocolate Stunts replays against the original's per-tick state dumps, which are downloaded on first use. All must match. |
| `tools/render_check.sh BUILD OUTDIR` | Renders a fixed set of pictures. Compare two builds with `tools/compare_pictures.sh A B`. |
| `tools/screen_check.sh BUILD` | Checks that the real window keeps changing through the title, intro and menus. |
| `tools/editor_compare/runner.py` + `compare.py` | Runs the track editor's scenarios in the original (DOSBox) and in ours, then shows them side by side. |
| `tools/inspection.sh` | Eight views of each of 20 random cars, for checking the drawing by eye. |

A single headless script runs with:

```sh
podman run --rm -e STUNTS_DIR=/data/ -v PATH:/data:Z -v "$PWD":/work:Z -w /work/game \
  docker.io/barichello/godot-ci:4.7.2 godot --headless --script res://tools/NAME.gd
```

`res://tools/check_scripts.gd` catches script errors that the export hides.

## Credits

The sharper menu backgrounds, opponent portraits and horizons, and the way the horizon is drawn at any tilt, come from [Chocolate Stunts](https://commonloon102.github.io/restunts-bb11/) (CommonLoon102); its pictures are included in `game/assets/updated_graphics/`.
