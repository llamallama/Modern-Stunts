# Development

This page covers building the game, its debug tools, and the checks that compare it with the original. [README.md](../README.md) covers what the game adds and how to run it. [tools.md](tools.md) describes every tool and its environment variables. [flags.md](flags.md) lists every flag.

## Build

You need podman. You don't need a local Godot install.

| Command | What it makes |
|---|---|
| `./build.sh Linux` | A debug export, `build/linux/modern-stunts`, with the native library |
| `./build.sh Windows` | A debug export, `build/windows/modern-stunts.exe`, with the native library |
| `./build.sh macOS` | A debug export, `build/macos/stunts.zip`, with an `.app` for Apple silicon Macs on macOS 26 or later. With `RELEASE=1`, it also runs on Intel Macs. |
| `./build.sh PortMaster` | A debug PortMaster port for ARM Linux handhelds, in `build/portmaster/` |
| `./build.sh` | The same as `./build.sh Linux` |
| `RELEASE=1 ./build.sh Linux` | A release export, `build/release/linux/modern-stunts`, and the same game as an AppImage in `build/release/stunts-appimage.tar.gz` |
| `native/build.sh [linux\|linux-arm64\|windows\|macos]` | Only the native library, in `game/bin/`. Linux is the default. |

The native library holds the sound machine, the AdLib chip, the MT-32, the C++ interpreter, the track probe, the unpacker for packed game files, and the rectangle copies for menu and dashboard pictures. Each export puts it beside the executable.

A debug export has the debug keys and flags. A release export leaves them out. When `stunts/`, `roms/`, `music/`, or `plugins/` is missing beside a debug export, the export uses the project root's folder. A debug export also loads the project root's `cars/`.

Every export runs Godot's official editor and templates in the `localhost/stunts-godot` image. `build.sh` builds it from `export/Containerfile`.

The macOS build runs on Linux too. The native library is compiled with Zig, whose Clang comes with macOS headers, so the build needs no Xcode. The export signs the app ad hoc. With `MACOS_SIGNING` set to a folder that holds the Developer ID certificate and the App Store Connect key, a release build also signs and notarizes it ([tools.md](tools.md#buildsh)).

The GitHub workflow, `.github/workflows/release.yml`, runs `RELEASE=1 ./build.sh` for Linux, macOS, Windows, and PortMaster, one job each. It keeps five files:

| File | What it holds |
|---|---|
| `stunts-appimage.tar.gz` | The Linux AppImage in a `Modern Stunts/` folder |
| `stunts-linux.tar.gz` | The Linux export in a `Modern Stunts/` folder |
| `stunts-macos.zip` | `Modern Stunts.app` in a `Modern Stunts/` folder |
| `stunts-windows.zip` | The Windows export in a `Modern Stunts/` folder |
| `stunts-portmaster.zip` | `Modern Stunts.sh`, and the arm64 export in a `modernstunts/` folder |

Each `Modern Stunts/` or `modernstunts/` folder also holds the player's empty folders: `stunts`, `roms`, `music/menus`, `music/radio`, and `plugins`. Beside them, `README.TXT` (from `export/README.TXT`) says what goes in each folder, and `THIRD-PARTY-NOTICES.txt` lists the licenses. The workflow runs on demand and on each `v*` tag. The macOS job signs and notarizes the app with the repository's secrets `MACOS_P12`, `MACOS_P12_PASSWORD`, `APPLE_API_KEY`, `APPLE_API_KEY_ID` and `APPLE_API_ISSUER`. A run on a tag publishes the five files as a GitHub release. A tag with a hyphen, such as `v1.0-rc1`, publishes a prerelease. Each job keeps the native library's object files in the Actions cache, so the next run recompiles only the sources that changed.

## Debugging in debug builds

### Keys

| Key | What it does |
|---|---|
| F | Switches to a free camera |
| Backspace | Resets the car |

### Flags

| Flag | What it does |
|---|---|
| `--place=x,row,deg` | Puts the car on a tile, with a heading |
| `--camera=N` | Picks the starting camera, 0 to 3 |
| `--opponent=N` | Picks the opponent |
| `--labels` | Writes each element's id and shape name over the track, with no car |
| `--window=WxH` | Opens a window of that size |
| `--cams="x,h,row,yaw,pitch;..." --out=DIR` | Saves pictures from fixed views |
| `--drive-shots=T1,T2 --input=BITS --out=DIR` | Saves frames at those ticks of a scripted drive |
| `--record=FILE` | Saves a session's keys per tick |
| `--replay=FILE` | Plays a `--record` file back |

### Driving a running game

`tools/input.sh start|send|stop` drives a running game with the keyboard and mouse. It also takes screenshots. [flags.md](flags.md) lists its commands.

### Testing on a handheld

1. Run `./build.sh PortMaster`, and copy the contents of `build/portmaster/` to the device's `ports/` folder.
2. In `Modern Stunts.sh` on the device, add `-- --perf-log --remote-input=FILE` to the end of the game's command line.
3. Start the port from PortMaster.

`--perf-log` writes the frame rate and frame times once a second to `log.txt` in the port folder. `--remote-input` runs each command that you append to FILE over SSH, with the player's settings, plugins, and controller still in use. Both flags work only in a debug build, which `./build.sh PortMaster` makes.

## Tests and regression checks

`run_tests.sh` and `replay_corpus.sh` run headless in the Godot container. `render_check.sh`, `screen_check.sh`, and `editor_compare` run a build on Xvfb. `inspection.sh` runs the build in a window on your display. All checks read the original's game folder from `STUNTS_DIR`, which defaults to `~/Downloads/stunts`.

Checks that run jobs in parallel leave `HEADROOM` threads free between them. The default is a quarter of the machine's threads, at least 2.

| Command | What it checks |
|---|---|
| `ONLY=<regex> tools/run_tests.sh [full]` | Physics, camera, opponents, interpreter, and tracks against the original's code. It also runs the plugin checks and the hostile file checks, `test_bad_files` and `test_attacks`. The default run takes minutes. `full` adds every element, every terrain, and random drives. It takes hours. |
| `tools/replay_corpus.sh` (`COUNT=`, `NAMES=`, `PLUGINS=`) | 6907 Chocolate Stunts replays against the original's per-tick state dumps. They run with no plugins, or through the plugin code with none registered. The script downloads the dumps on first use. All replays must match. |
| `tools/render_check.sh BUILD OUTDIR` | Renders a fixed set of pictures with one build. `tools/compare_pictures.sh A B` compares two such folders pixel by pixel. |
| `tools/screen_check.sh BUILD` | Checks that the real window keeps changing through the title, intro, and menus. Closing the window must log no script error. |
| `tools/editor_compare/runner.py` and `compare.py` | Runs the track editor's scenarios in the original under DOSBox Staging and in a debug build. `compare.py` then sets the pictures side by side. |
| `tools/inspection.sh` | Draws eight views of each of 20 cars, to check by eye. |

### One headless script

This command builds the image and runs a single headless script:

```sh
podman build -t localhost/stunts-godot export
podman run --rm -e STUNTS_DIR=/data/ -v PATH:/data:Z -v "$PWD":/work:Z -w /work/game \
  localhost/stunts-godot godot --headless --script res://tools/NAME.gd
```

`res://tools/check_scripts.gd` catches script errors that the export hides.

## Website

`website/` is the site at [modernstunts.com](https://modernstunts.com/). It is plain HTML and CSS. Its one script, `play.js`, runs the start screen's play button. `.github/workflows/pages.yml` publishes the folder to GitHub Pages when `website/` changes on main.

To view it, serve the folder and open it in a browser:

```sh
python3 -m http.server --directory website
```
