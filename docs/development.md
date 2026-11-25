# Development

This page covers building the game, its debug tools and the checks that compare it with the original. `README.md` covers what the game adds and how to run it.

## Build

You need podman. You don't need a local Godot install.

```sh
./build.sh Linux            # debug export to build/linux/stunts, with the native library
RELEASE=1 ./build.sh Linux  # release export to build/release/linux/stunts
native/build.sh             # only the native library, for sound and the C++ interpreter, to game/bin/
```

Debug exports include the debug flags and keys, and release exports leave them out. Windows exports build too. They lack the native library, so they have no AdLib or MT-32 sound and use a slower interpreter.

## Debugging in debug builds

- F switches to a free camera, and Backspace resets the car.
- `--place=x,row,deg` puts the car on a tile with a heading, `--camera=N` picks the camera, and `--opponent=N` picks the opponent.
- `--labels` writes each element's id over the track, and `--soundboard` plays every sound on demand.
- `--cams="x,h,row,yaw,pitch;..." --out=DIR` saves pictures from fixed views. `--drive-shots=T1,T2 --input=BITS --out=DIR` saves frames at those ticks of a scripted drive.
- `--record=FILE` saves a session's keys per tick, and `--replay=FILE` plays them back.
- `tools/input.sh start|send|stop` drives a running game by keyboard and mouse and takes screenshots. `docs/flags.md` lists its commands.

## Tests and regression checks

All checks run headless in the Godot container against the original's game folder, `STUNTS_DIR`, which defaults to `~/Downloads/stunts`. Checks that run jobs in parallel leave `HEADROOM` threads free between them, by default a quarter of the machine's threads.

| Command | What it checks |
|---|---|
| `ONLY=<regex> tools/run_tests.sh [full]` | Physics, camera, opponents, interpreter and tracks against the original's code, plus the plugin checks and the hostile file checks, `test_bad_files` and `test_attacks`. The default run takes minutes, and `full` takes hours. |
| `tools/replay_corpus.sh` (`COUNT=`, `NAMES=`, `PLUGINS=`) | 6907 Chocolate Stunts replays against the original's per-tick state dumps, with no plugins, or through the plugin code with none registered. The script downloads the dumps on first use. All replays must match. |
| `tools/render_check.sh BUILD OUTDIR` | Renders a fixed set of pictures. `tools/compare_pictures.sh A B` compares two builds. |
| `tools/screen_check.sh BUILD` | Checks that the real window keeps changing through the title, intro and menus, and that closing the window logs no script error. |
| `tools/editor_compare/runner.py` and `compare.py` | Runs the track editor's scenarios in the original under DOSBox and in ours, then shows them side by side. |
| `tools/inspection.sh` | Draws eight views of each of 20 random cars for checking by eye. |

This command runs a single headless script:

```sh
podman run --rm -e STUNTS_DIR=/data/ -v PATH:/data:Z -v "$PWD":/work:Z -w /work/game \
  docker.io/barichello/godot-ci:4.7.2 godot --headless --script res://tools/NAME.gd
```

`res://tools/check_scripts.gd` catches script errors that the export hides.

## Merging into main

A git hook refuses any update of main that brings in code without a security audit stamp on the commit it brings in. Markdown files count as prose, not code. Turn the hook on once in the main checkout:

```sh
git config core.hooksPath "$PWD/.githooks"
```

`python3 .claude/scripts/secaudit_stamp.py --passed BRANCH` stamps the branch's last commit, and `/secaudit diff BRANCH` runs it when its audit passes. To skip the hook for one command, run `git -c core.hooksPath=/dev/null COMMAND`.


`docs/flags.md` lists every flag, and `docs/tools.md` describes every tool and its environment variables.
