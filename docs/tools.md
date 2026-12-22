# Tools

This page lists the project's build scripts, checks, and generators. For each one it gives the usage line, what the tool does, and the environment variables it reads.

Each script finds the project root itself, so you can run it from any folder. The shell scripts change to the project root first, so relative paths that you give them, in arguments or environment variables, start there. The Python scripts and `compare_pictures.sh` take relative paths from your current folder.

`STUNTS_DIR` is the original game's folder. Each section gives the tool's default for it.

## Building

### build.sh

`[RELEASE=1] ./build.sh [Linux|Windows|macOS|PortMaster ...]`

This script exports the game with Godot in a podman container. With no platform named, it exports Linux. Before each export, it runs `native/build.sh` for that platform.

| Export | Output |
| --- | --- |
| Debug, Linux | `build/linux/modern-stunts` |
| Debug, macOS | `build/macos/stunts.zip` |
| Debug, PortMaster | `build/portmaster/`: `Modern Stunts.sh`, `port.json`, and `modernstunts/` with the arm64 game, its library and the player's empty folders |
| Release, Linux | `build/release/linux/modern-stunts`, `build/release/Modern-Stunts-x86_64.AppImage` from `appimage/build.sh`, and `build/release/stunts-appimage.tar.gz`, which holds the AppImage in `Modern Stunts/` |
| Release, macOS | `build/release/macos/stunts-macos.zip` |
| Release, PortMaster | `build/release/portmaster/`, laid out as the debug one |

A debug export has `Debug.ENABLED`. That turns on the free camera, the car reset, and the debug flags ([flags.md](flags.md)).

| Variable | Default | Meaning |
| --- | --- | --- |
| `RELEASE` | not set | When set, makes release exports. |
| `MACOS_SIGNING` | not set | A folder with `developer_id.p12`, `p12-password.txt` and `AuthKey_<key ID>.p8`. With `RELEASE`, it signs the macOS app with that Developer ID certificate, notarizes it with that App Store Connect key, and staples the ticket. rcodesign reads only the older `.p12` encryption, so make the file with `openssl pkcs12 -export -legacy`. |
| `APPLE_API_ISSUER` | not set | The App Store Connect key's issuer ID, needed with `MACOS_SIGNING`. |

Every export runs in `localhost/stunts-godot`, which the script builds from `export/Containerfile`. The image holds Godot's official Linux editor and its Linux (x86_64 and arm64), Windows and macOS export templates, checked against the release's SHA-512 sums, and rcodesign, checked against its SHA-256. `tools/run_tests.sh` and `tools/replay_corpus.sh` build and use it too. The macOS export signs the app ad hoc. With `MACOS_SIGNING`, `export/sign_macos.sh` signs it again with rcodesign and notarizes it, because Godot's exporter refuses to use rcodesign on an app that holds a GDExtension library.

### native/build.sh

`[RELEASE=1] native/build.sh [linux|linux-arm64|windows|macos]`

This script builds the native library in a compiler image, `localhost/stunts-native`, made from `native/Containerfile`. The default platform is Linux.

| Platform | Output |
| --- | --- |
| `linux` | `game/bin/libstunts_native.linux.x86_64.so` |
| `linux-arm64` | `game/bin/libstunts_native.linux.arm64.so`, built with Zig for glibc 2.28, which Godot's own Linux templates need |
| `windows` | `game/bin/libstunts_native.windows.x86_64.dll`, built with MinGW |
| `macos` | `game/bin/libstunts_native.macos.arm64.dylib`, built with Zig for macOS 26 or later |
| `macos`, with `RELEASE=1` | `game/bin/libstunts_native.macos.universal.dylib`, built with Zig for arm64 and x86_64 on macOS 26 or later, then joined with `llvm-lipo` |

The library holds the sound machine, the AdLib chip, the MT-32, the C++ interpreter core, the track probe, the unpacker for packed game files, and `NativeBitmap`'s rectangle copies for menu and dashboard pictures.

The first run fetches three libraries into `native/third_party/`: godot-cpp 4.4, ymfm, and Munt (libmt32emu 2.7.3). It also writes Munt's `config.h`. Every run rebuilds the compiler image when `native/Containerfile` has changed.

Zig's Clang comes with macOS headers and a libSystem stub, so the macOS build needs no Xcode SDK. godot-cpp builds for macOS only through osxcross, so `native/scons_tools/macos.py` replaces its macOS tool through godot-cpp's `custom_tools` option. The library uses no Apple framework. `native/scons_tools/linux.py` builds arm64 with Zig the same way and leaves x86_64 to godot-cpp's Linux tool.

## Parallel jobs

### tools/headroom.sh

Every tool that runs jobs in parallel uses this file, so all of them follow one rule. Together they leave `HEADROOM` threads free for the rest of the machine.

- The shell tools source it.
- `tools/editor_compare/runner.py` and `tools/gallery.py` run it. Run alone, it prints `LOAD_MAX`.

Before a tool starts a new job, it waits until the job it started last runs. A job runs once its command has started or it has ended. When that takes longer than `START_LIMIT`, the tool stops with exit code 2.

Then the tool starts the new job only when both of these hold:

- Fewer than `JOBS` of its jobs are running.
- The system is less busy than `LOAD_MAX`.

When none of the tool's jobs is running, it starts the next one anyway. A tool therefore never waits forever behind other work.

"Busy" is the higher of two numbers: the 1-minute load average and the number of processes running now. The load average takes a minute to see a new job.

Game windows render in software, with Mesa's llvmpipe. Each of the `JOBS` windows gets its share of `LOAD_MAX` as `LP_NUM_THREADS`.

| Variable | Default | Meaning |
| --- | --- | --- |
| `HEADROOM` | A quarter of the threads, at least 2 | The threads to leave free. |
| `LOAD_MAX` | Computed, not read | The number of threads less `HEADROOM`, at least 1. |
| `START_LIMIT` | 30 | The seconds a job has to start running. |

## Checks

### tools/run_tests.sh

`[ONLY=regex] tools/run_tests.sh [full]`

This script runs the headless checks against the original's code. All jobs run in one container, which starts and imports the project once. The default run takes minutes. A `full` run takes hours.

Before any job, the script checks the native library, `game/bin/libstunts_native.linux.x86_64.so`. It stops with exit code 2 when the library is missing or older than a file under `native/src/`. Every comparison with the original fails on an old library, so rebuild it with `native/build.sh`.

Each job runs one script of `game/tools/` with the settings shown. These are the jobs of every run:

| Job | Script and settings | What it tests |
| --- | --- | --- |
| `check_tracks` | `check_tracks.gd` | The validation tracks pass the original's track check. |
| `vm` | `test_vm.gd` | The GDScript interpreter. |
| `vm_native` | `test_vm.gd`, `VM=native` | The C++ interpreter. |
| `camera` | `test_camera_diff.gd` | The camera. |
| `guide_default` | `test_guide_diff.gd` | The tail of `player_op` on the default track. |
| `guide_v01` | `test_guide_diff.gd`, `TRACK=validation/V01ROAD.TRK` | The same on `V01ROAD`. |
| `physics_default` | `test_physics_diff.gd` | The scripted drive on the default track. |
| `physics_extra` | `test_physics_diff.gd`, `EXTRA=1` | The start gate posts, the warning signs, and the map edges. |
| `physics_elements` | `test_physics_diff.gd`, `ELEMENTS=85,52,36,34 LANES=0,-150,150` | Four elements. |
| `physics_opponent` | `test_physics_diff.gd`, `OPP=1 TICKS=600` | Car against car. |
| `opponent_intro` | `test_opponent_diff.gd`, `MODE=intro TICKS=460` | The 3D intro's drive. |
| `opponent` | `test_opponent_diff.gd`, `OPP=1 TICKS=500` | Driver 1 for 500 ticks. |
| `leaks` | `test_leaks.gd` | Objects left over after races. |
| `plugins` | `test_plugins.gd` | The plugin API. |
| `core` | `test_core.gd` | Core cases with no plugin: car scales, rumble, scenery drawings, the circle button. |
| `shipped_plugins` | `test_shipped_plugins.gd` | The game's own plugins. |
| `core_names` | `check_core_names.gd` | Core code that names a shipped plugin. |
| `frame_waits` | `check_frame_waits.gd` | Frame waits outside `NextFrame.of`. |
| `bad_files` | `test_bad_files.gd` | Damaged files. |
| `attacks` | `test_attacks.gd` | Hostile files. |
| `pack` | `test_pack.gd` | The C++ unpacker against the GDScript one. |
| `aero` | `test_aero.gd` | The cars' aero tables. |
| `scripts` | `check_scripts.gd` | Every script of the project compiles. |
| `replay_corpus` | `replay_corpus.gd`, `COUNT=5` | The first 5 corpus replays. |

The `replay_corpus` job runs only when `tools/replay_corpus.sh` has set up the replays and state dumps. Otherwise the script prints a `SKIP` line for it.

A `full` run replaces the `opponent` job and adds these jobs:

| Job | Script and settings | What it tests |
| --- | --- | --- |
| `opponent` | `test_opponent_diff.gd`, `TICKS=1500` | Every driver for 1500 ticks. |
| `opponent_finish` | `test_opponent_diff.gd`, `OPP=6 TICKS=4000` | Driver 6 to its finish. |
| `elements_N` | `test_physics_diff.gd`, `ELEMENTS=...` | Every element, split into `JOBS` parts. |
| `terrain_ID` | `test_physics_diff.gd`, `TERRAIN=ID` | Each terrain id. |
| `random_default` | `test_physics_diff.gd`, `RANDOM=2500 SEED=1` | A random drive on the default track. |
| `random_NAME` | `test_physics_diff.gd`, `RANDOM=2500 SEED=1` | A random drive on each validation track. |

The opponent, guide, and physics jobs also set `NEED`, the cases that each drive must reach.

A job passes when its script exits 0 and its output has no `SCRIPT ERROR` or `Parse Error` line. A job fails when it runs longer than `TIME_LIMIT`. The run stops with exit code 2 when the image build runs longer than `BUILD_LIMIT` or the project import runs longer than `IMPORT_LIMIT`.

| Variable | Default | Meaning |
| --- | --- | --- |
| `ONLY` | All jobs | A regular expression. Only the jobs whose names match run, for example `ONLY="physics|camera"`. |
| `JOBS` | `LOAD_MAX` | The jobs that run at once. |
| `TIME_LIMIT` | 1800, or 14400 with `full` | The seconds per job. |
| `BUILD_LIMIT` | 1800 | The seconds for the image build. |
| `IMPORT_LIMIT` | 600 | The seconds for the project import. |
| `STUNTS_DIR` | `~/Downloads/stunts` | The game folder. |

Exit codes:

| Code | Meaning |
| --- | --- |
| 0 | Every job passed. |
| 1 | A job failed. |
| 2 | No job ran: the library is missing or old, the image build or the import failed or ran over its limit, or `ONLY` matches no name. |

Output: `scratch/tests/NAME.txt` for each job, `scratch/tests/import.txt` for the import, and `scratch/tests/results.log` with one `PASS` or `FAIL` line per job.

### tools/replay_corpus.sh

`[COUNT=N] [NAMES=0001,0002] [JOBS=N] [PLUGINS=path] tools/replay_corpus.sh`

This script plays the 6907 replays of Chocolate Stunts through `game/tools/replay_corpus.gd`. On every tick, it compares the port's state with the original's own state. All the replays must match.

What it needs:

- The Chocolate clone, `scratch/chocolate/repo`, with its `replays.zip` and car packs, in the `scratch/` folder of the main checkout.
- The state dumps, `scratch/oracles/BINs.zip`. When they are missing, the script downloads them, 1.35 GB, from this repository's `oracles-1` release. That release is a copy of `BINs.zip` from github.com/CommonLoon102/restunts4d-oracles v1.0.5.
- The cars, in `scratch/oracles/cars/`. The first run makes this folder. It copies the main checkout's `cars/` and Chocolate's car packs into it, with upper-case file names.
- The native library in `game/bin/`. Without it, the script runs about 15 times slower.

The replays are the original's, so the script never switches a plugin on. With `PLUGINS=path`, the race runs through the plugin code with no plugin registered.

The script splits the replays into four shards per job. It prints a progress line each time a shard ends. A shard fails when it runs longer than `REPLAY_LIMIT` seconds for each of its replays. The run stops with exit code 2 when the image build runs longer than `BUILD_LIMIT` or the project import runs longer than `IMPORT_LIMIT`.

| Variable | Default | Meaning |
| --- | --- | --- |
| `COUNT` | All 6907 | Only the first N replays. |
| `NAMES` | All | Only these replays. |
| `PLUGINS` | Vanilla | `path`: the plugin code, with nothing registered. |
| `JOBS` | `LOAD_MAX` | The shards that run at once. |
| `REPLAY_LIMIT` | 60 | A shard's seconds for each of its replays. |
| `BUILD_LIMIT` | 1800 | The seconds for the image build. |
| `IMPORT_LIMIT` | 600 | The seconds for the project import. |
| `STUNTS_DIR` | `~/Downloads/stunts` | The game folder. |

Output in `scratch/replay_corpus/`:

| File | Contents |
| --- | --- |
| `shard_N.txt` | One line per replay, written as each replay ends. |
| `differs.txt` | The replays that differ. |
| `skipped.txt` | The replays that could not run, with the reason. |
| `errors.txt` | The replays during which the port logged script errors. |
| `timeouts.txt` | The shards that ran over their time limit. |
| `import.txt` | The output of the project import. |

Exit codes:

| Code | Meaning |
| --- | --- |
| 0 | Every replay ran and matched, with no script errors. |
| 1 | Anything else, including skipped replays and shards that died or ran over their limit. |
| 2 | The Chocolate clone is missing, the download failed, the image build or the import failed or ran over its limit, or a script does not parse. |

### tools/render_check.sh

`[ONLY=regex] [JOBS=N] tools/render_check.sh BUILD OUTDIR`

This script renders a fixed set of pictures with one debug build. First it deletes the files that it writes in `OUTDIR`, for every run. It leaves other files there. Run it before and after a change that must not alter the output. Then compare the two folders with `tools/compare_pictures.sh`.

The runs:

| Runs | Pictures |
| --- | --- |
| `cams_*` | Overviews of `all_items_1` to `3` and `terrain_all`, and views of `corkscrew`. |
| `cells_*` | A close view of every cell of `all_items_1` to `3` and `terrain_all`. |
| `labels` | The labels. |
| `sequence` | The hill sequence. |
| `drive_*` | The intro and drive shots in every camera mode, with and without the dashboard. |
| `crash_*`, `sink_*` | Crash cracks, the explosion, debris, and sinking. |
| `place`, `msg_*`, `finish` | A placed car and the in-race messages. |
| `terr` | A custom car. |
| `ramps` | A drive on `ramp_s`. |
| `replay` | A scripted replay through Godot's Movie Maker. |
| `gallery_*` | Six shapes of the review gallery. |

Two runs of the same build give identical pictures. The clouds are fixed (`--cloud-random=5`), and so are the frame times (`--fixed-fps 20`).

Each window has its own Xvfb display, the size of the window. The windows render in software, so compare their pictures only with pictures from this script. The game waits for its window to reach the size asked for, and quits with an error if it never does.

The replay runs alone after the others, because it writes an `override.cfg` beside the build.

A run fails when any of these happens:

- It takes more than 300 seconds, or it crashes.
- A picture is missing, or its size is wrong.
- A picture has one colour only, or ImageMagick cannot read it.

A pass means that every picture was rendered. It does not mean that any picture is right. Only a comparison with `tools/compare_pictures.sh`, or a look at the pictures, can tell that.

| Variable | Default | Meaning |
| --- | --- | --- |
| `ONLY` | All runs | A regular expression. Only the runs whose names match run. |
| `JOBS` | Half the threads, at most `LOAD_MAX` | The game windows at once. |
| `STUNTS_DIR` | `~/Downloads/stunts` | The game folder. |

It prints `PASS` and exits 0 when every run passes. It exits 1 when a run fails or a log shows a script error. It needs ImageMagick.

Output: `OUTDIR/RUN/*.png` and `OUTDIR/log_RUN.txt`.

### tools/compare_pictures.sh

`tools/compare_pictures.sh A B`

This script compares every `.png` under `A` with the file at the same path under `B`. When the two files differ, it compares their sizes, then their pixels with ffmpeg. It prints a count at the end.

| Line | Meaning |
| --- | --- |
| `MISSING` | The picture is not in `B`. |
| `SIZE` | The two pictures differ in size. |
| `DIFF` | The pixels differ, or ffmpeg cannot read a picture. |
| `TIMEOUT` | ffmpeg ran longer than `PICTURE_LIMIT` on one of the two pictures. |

It splits the pictures into four shards per job. Each ffmpeg decodes one picture on one thread.

| Variable | Default | Meaning |
| --- | --- | --- |
| `JOBS` | `LOAD_MAX` | The shards that run at once. |
| `PICTURE_LIMIT` | 60 | The seconds for ffmpeg to read one picture. |

| Code | Meaning |
| --- | --- |
| 0 | Every picture matches. |
| 1 | A picture is missing, differs, or ran over `PICTURE_LIMIT`. |
| 2 | `A` holds no pictures. |

### tools/screen_check.sh

`tools/screen_check.sh BUILD [OUTDIR]`

This script drives a debug build through the title pictures, the 3D intro, and a few menus. The default `OUTDIR` is `scratch/screen_check`. First the script deletes the step pictures that it writes there. It leaves other files there.

One window runs at 1920x1440 on its own Xvfb display, with `--input-script` and `--fixed-fps 20`. At each step, the script saves the window's real picture. That is the viewport's texture, not the menu's own pixels.

No step waits a set time. Each waits with the input script's `screen` command until the next screen waits for input, or with `changed` until the picture changes. A wait that passes 60 seconds of real time quits the game with exit code 1, and the check fails.

The steps:

1. The "prod" picture.
2. The "titl" picture.
3. Three moments of the 3D intro.
4. Enter, to the main menu.
5. The pointer on the Option button.
6. A click into the Options menu.
7. Escape, back to the main menu.

The check fails when any of these happens:

- Two pictures in a row are the same file, as when a screen freezes on its first picture.
- A picture is missing.
- The game exits with an error, or a run takes more than 300 seconds.
- A log has a `SCRIPT ERROR` line.

Then the script starts the game three more times. It closes the window with the input script's `close` command: during the intro, in the Options menu, and in the replay menu. A `SCRIPT ERROR` line in any of these logs fails the check too.

`STUNTS_DIR` is the game folder, default `~/Downloads/stunts`. The script exits 1 when the check fails.

### tools/inspection.sh

`tools/inspection.sh [ID ...]`

This script renders one picture per car, with eight views of it. Then it opens every picture in one Loupe window, where the arrow keys go from car to car. Run it only for "inspection time".

The eight views:

| Row | Views |
| --- | --- |
| Top | Front right, front left, rear right, and rear left, at 45 degrees. |
| Bottom | The same four, at 28 degrees off the nose or tail. |

The camera is 15 degrees up and 1.45 bounding radii away (`VIEWS` in `game/gallery.gd`).

With car ids as arguments, it renders only those cars. Without them, it picks 20 cars:

- MCMU and TERR.
- Every H3D car in the project's `cars/` folder.
- Four packed cars of the original.
- Four 3SH cars of the game folder.
- Four 3SH cars of the project's `cars/` folder.
- Random cars for the rest.

ffmpeg joins each car's eight views into one picture. When ffmpeg fails or takes more than 60 seconds for a car, the script exits 1 and does not open Loupe.

| Variable | Default | Meaning |
| --- | --- | --- |
| `ALL` | 0 | `1`: every car. |
| `COUNT` | 20 | The number of cars. |
| `JOBS` | Half the threads, at most `LOAD_MAX` | The cars that render at once. |
| `INSPECTION_OUT` | `scratch/inspection` | The output folder. Each car's picture is `ID.png`. Without car ids, the script first deletes the files that it wrote there for earlier cars. |
| `INSPECTION_BIN` | `./build/linux/modern-stunts` | The build, for before and after comparisons. |
| `INSPECTION_FLAGS` | None | Extra game flags. `--cloud-random=5` fixes the clouds, so runs repeat. |
| `INSPECTION_NO_VIEW` | 0 | `1`: does not open Loupe. |
| `STUNTS_DIR` | `~/Downloads/stunts` | The game folder. |

### tools/editor_compare/

These scripts run the track editor's scenarios (`scenarios.txt`) in the original under DOSBox and in ours. Each side runs many scenarios at once on its own Xvfb displays. The docstring of `runner.py` lists the scenario steps.

| Command | What it does |
| --- | --- |
| `runner.py calibrate` | Saves the screen signatures. Run it once, and again after DOSBox changes. |
| `runner.py dosbox [--workers N] [--run NAME] [ID ...]` | Runs the scenarios in the original, in the DOSBox Staging Flatpak. |
| `runner.py godot [--workers N] [--run NAME] [ID ...]` | Runs the same scenarios in ours. |
| `compare.py [RUN]` | Writes `scratch/editor_compare/out/RUN/index.html` and `report.txt`. |
| `gen_tracks.py DIR` | Writes the generated tracks that some scenarios need. `runner.py` runs it every time. |

Options of `runner.py`:

| Option | Default | Meaning |
| --- | --- | --- |
| `ID ...` | All scenarios | The scenarios to run. |
| `--workers N` | 8, at most `LOAD_MAX` | The scenarios at once. It is also never more than the number of scenarios. |
| `--run NAME` | `latest` | The run's name, the folder under `scratch/editor_compare/out/`. |

When you run some scenarios again, their results replace the earlier ones. The other results stay.

`compare.py` sets the pictures side by side, with their differing pixels in red. A pair of pictures matches only when no pixel differs. Both sides capture the game's own 320x200 frame: DOSBox's raw capture, and our `menu_shot` input script command. The mouse pointer is blanked on both sides unless the scenario says `keep pointer`. The report passes or fails each scenario.

| Variable | Default | Meaning |
| --- | --- | --- |
| `GODOT_BUILD` | `build/linux/modern-stunts` | Our build, a debug build. |
| `NO_OPEN` | Not set | When set, `compare.py` does not open the page in the browser. |
| `STUNTS_DIR` | `~/Downloads/stunts` | The game folder. |
| `HEADROOM` | | As in `tools/headroom.sh`. |

The scripts need Xvfb, xdotool, xwd, and ImageMagick. They never write to `STUNTS_DIR`. Each scenario runs on a fresh copy.

Every wait in `runner.py` is for an event and has a timeout. A timeout is an error. The waits are these:

- A screen is up. DOSBox shows the screen's signature, or ours reports the screen through the input script's `screen` command.
- The picture is still. For 0.7 seconds it shows at most two pictures, so a blinking cursor or button frame still counts as still. Every shot waits for this first.
- The picture has changed. It shows a picture that the last still picture did not include.
- DOSBox has written every capture in full.
- Ours has run every input script command sent so far. The runner sends our commands one step at a time and looks at `menu_shot` pictures between steps.

Ours runs at `--fixed-fps 60 --max-fps 60`, so its clock keeps to real time while the runner waits, as DOSBox's clock does.

A new scenario starts only after the scenario started before it is running, and only when the system is less busy than `LOAD_MAX`. The tool reads `LOAD_MAX` from `tools/headroom.sh`.

## Driving the game

### tools/input.sh

`tools/input.sh start [game flags ...]`, `tools/input.sh send 'CMD' ['CMD' ...]`, `tools/input.sh stop`

This script drives a running debug build by keyboard and mouse through `--input-script`. The commands are in [flags.md](flags.md#input-script-commands).

| Command | What it does |
| --- | --- |
| `start` | Launches the game on a fresh command file. The game's output goes to `$DIR/game.log`. |
| `send` | Appends the commands and waits until the game has run them. Then it prints what they wrote to `$DIR/commands.txt.log`: log text and errors. |
| `stop` | Sends `quit` and waits for the game to end. After `TIMEOUT` seconds, it stops the game. |

The game needs the game folder: `--data-dir=PATH`, `STUNTS_DIR`, or `stunts/` beside the build.

| Variable | Default | Meaning |
| --- | --- | --- |
| `DIR` | `scratch/input` | The folder of the command file. |
| `GAME` | `build/linux/modern-stunts` | The build. |
| `TIMEOUT` | 120 | The seconds to wait for `send` or `stop`. |

The script launches the game from the project root. Relative paths in the flags, and in commands such as `shot`, start there ([flags.md](flags.md#relative-paths)).

### tools/dosbox.sh

`tools/dosbox.sh [ARGS ...]`

This script runs the original in the DOSBox Staging Flatpak with `tools/dosbox/stunts.conf`. It passes its arguments on to DOSBox.

Among its settings, that configuration file does these things:

- It mounts `~/Games/Modern Stunts` as `C:`.
- It sets 10000 cycles.
- It runs `STUNTS_K.EXE` in `C:\stunts`.

| Variable | Default | Meaning |
| --- | --- | --- |
| `X11` | 0 | `1`: runs DOSBox under XWayland instead of Wayland. |

## Generators

### tools/gen_bto.py

`tools/gen_bto.py RESTUNTS/src/restunts/asmorig`

This script translates the original's routines into `game/sim/bto_data.gd` for the interpreter, `game/sim/bto_vm.gd`. The output holds the whole data segment at its real offsets.

| Source | From |
| --- | --- |
| The routines and the data segment | The original listing, restunts' `asmorig/` |
| The AdLib driver | restunts' `AD15.DRV` |
| The MT-32 driver | The game folder's `MT15.DRV`, a later version than restunts' |

- `tools/drv_listing.py` disassembles both drivers with objdump.
- The output stores the SHA-256 of both driver files. The game checks it before it runs a driver.
- `gen_bto.py` adds one instruction to the MT-32 driver's entry 21h: the older driver's reload of `es:bx`. Without it, crash sounds are muted.
- The code segment in the data image's far pointers is `CODE_SEG`, read from `game/sim/bto_vm.gd`. GDScript is the one source of the interpreter's constants. The C++ core receives them at load.

| Variable | Default | Meaning |
| --- | --- | --- |
| `ALL_ERRORS` | Not set | When set, lists every routine that does not translate, instead of stopping at the first. |
| `STUNTS_DIR` | `~/Downloads/stunts` | The game folder, for `MT15.DRV`. |

### tools/gen_track_objects.py

`tools/gen_track_objects.py RESTUNTS/src/restunts/asmorig/dseg.asm game/sim/material_colors.gd > game/sim/track_objects.gd`

This script reads restunts' `dseg.asm` and writes two files:

| File | Contents |
| --- | --- |
| `track_objects.gd` (standard output) | The track object table, with each element's low-detail shape name, and the terrain table. |
| `material_colors.gd` (second argument) | The material colors and patterns. |

### tools/gen_test_tracks.py

`tools/gen_test_tracks.py`

This script writes test tracks into `tracks/`.

| Track | Contents |
| --- | --- |
| `all_items_N.trk` | Every element id, each in its own 3x3 cell. |
| `terrain_all.trk` | Every terrain id, each in its own 3x3 cell. |
| `surfaces.trk`, `ramp_s.trk`, `bridge.trk`, `corkscrew.trk` | Test layouts, described in the script. |

### tools/gen_validation_tracks.py

`tools/gen_validation_tracks.py`

This script writes the validation tracks `V01ROAD` to `V19SCENE` into `tracks/validation/`. Together they place every element that the editor can place, and the original can load them. The script's docstring lists what each track holds.

It exits 1 when a track is not built. After a change to the script, run `game/tools/check_tracks.gd`.

### tools/gallery.py

`python3 tools/gallery.py [--index-only] [DIR]`

This script builds the review gallery in `DIR`, default `gallery/`. It runs `./build/linux/modern-stunts`, so run `./build.sh Linux` first. The game finds its folder through `STUNTS_DIR` or `stunts/` beside the build.

The gallery has shapes, cars, the validation tracks, and a few sequences. `DIR/index.html` lists every picture with the view it shows. `--index-only` only rewrites the index.

It drops pictures that are almost all ground and sky. The game writes the ground and sky colors to `DIR/ground_sky.txt`. It prints each picture it drops and lists it in `DIR/dropped.txt` and in the index. It runs at most `LOAD_MAX` ffmpeg processes at once.

The game runs in the script's own 1920x1440 Xvfb display with the Dummy audio driver, so the desktop never changes a picture's size. Each run of the game writes its output to `DIR/logs/NAME.log`.

It stops with exit code 1 at the first of these:

- Xvfb reports no display within 30 seconds.
- The game exits with an error, runs past an hour, or logs a `SCRIPT ERROR` or `Parse Error` line.
- The game does not write a picture that the run asked for.
- ffmpeg cannot read a picture or runs past a minute on it.

## Shared helpers

These files serve the tools above. You do not run them directly.

| File | Role |
| --- | --- |
| `tools/xvfb.sh` | Starts an Xvfb display, for `render_check.sh` and `screen_check.sh`. It fails as soon as Xvfb exits without reporting its display, or after 30 seconds without a report. |
| `tools/track_table.py` | Reads the object table from `game/sim/track_objects.gd`, for the track generators, `render_check.sh`, and `run_tests.sh`. |
| `tools/trk_file.py` | The `.trk` layout that `gen_test_tracks.py`, `gen_validation_tracks.py`, and `editor_compare/gen_tracks.py` share. |
| `tools/test_cells.py` | The 3x3 cells of the test tracks, for `gen_test_tracks.py` and `render_check.sh`. |
| `tools/drv_listing.py` | Disassembles a sound driver, for `gen_bto.py`. |
| `game/tools/headless_tool.gd` | `HeadlessTool`, the base of every headless tool. |
| `game/tools/plugin_test_base.gd` | What `test_plugins.gd` and `test_shipped_plugins.gd` share. |
| `game/tools/hostile_files.gd` | The hostile inputs that `test_bad_files.gd`, `test_attacks.gd` and `test_pack.gd` use, and the check that compares the loop steps a reader counts on a hostile and a benign input. |
| `game/tools/car_state_bridge.gd` | `CarStateBridge`: writes the port car's fields into the translated routines' memory, for the diff tests. |

## Headless tools (game/tools/)

Each tool runs headless from `game/`, with the game folder mounted at `/data/`. Build the image first:

```sh
podman build -t localhost/stunts-godot export
podman run --rm -e STUNTS_DIR=/data/ -v PATH:/data:Z -v "$PWD":/work:Z -w /work/game localhost/stunts-godot godot --headless --script res://tools/NAME.gd
```

`STUNTS_DIR` is the game folder, with a trailing slash. The tools have no default for it. Pass other environment variables with more `-e NAME=VALUE` options.

Every tool extends `HeadlessTool`. Any engine or script error logged during the run makes the tool exit 1, even when its own verdict was a pass. A warning does not.

| Code | Meaning |
| --- | --- |
| 0 | Pass. |
| 1 | Fail, or an error was logged. |
| 2 | A file could not be read, or nothing could be compared. |

The table in [tools/run_tests.sh](#toolsrun_testssh) shows which tools run there and with what settings.

### game/tools/check_core_names.gd

This check fails when core code names a shipped plugin. Core is every script outside `game/plugins/` and `game/tools/`.

- It looks for each plugin's id and for the action ids that the plugin adds, such as `boost.use`.
- An id without an underscore, such as `boost`, counts only in quotes or before `.` or `:`. So a local variable named `boost` passes.

It prints each hit and `core names: N plugins, M hits`. It reads no environment variables.

### game/tools/check_frame_waits.gd

This check fails when a script waits for `process_frame` or `physics_frame` without `NextFrame.of`. A direct wait lets a menu loop run after the window closes and the race is freed. It skips `game/tools/` and `game/next_frame.gd`.

It prints each hit and `frame waits: N outside NextFrame.of`. It reads no environment variables.

### game/tools/check_scripts.gd

This check compiles every script of the project. The export does not do that. Parse and type errors show up as `SCRIPT ERROR` lines.

It prints `scripts: N loaded, M failed`. It reads no environment variables. `run_tests.sh` runs it as the `scripts` job.

### game/tools/check_tracks.gd

This check runs the original's `track_setup` on every `.TRK` file in `tracks/validation/`. It prints each track's verdict and its sign count. The game would refuse a track that does not print `ok`.

### game/tools/plugin_docs.gd

This tool writes the generated pages of `docs/plugins/` from the code's tables:

| Page | Source |
| --- | --- |
| `hooks.md` | The hooks |
| `features.md` | The features |
| `sim-routines.md` | The sim routines |
| `view-entries.md` | The view entries |
| `input-actions.md` | The input actions |
| `stunts-plugin.md` | The `##` comments of `StuntsPlugin` and its group objects |

It exits 1 when it cannot write a page. `run_tests.sh` does not run it.

| Variable | Default | Meaning |
| --- | --- | --- |
| `OUT` | The project's `docs/plugins` | The folder to write to. |

### game/tools/replay_corpus.gd

This tool plays replays through `Race`. On each tick, it compares the player's and the opponent's positions with the original's state dumps. At the end, it compares the end values.

It prints one line per replay: `ok`, `DIFFERS` with the first differing tick, or `skipped` with the reason. `tools/replay_corpus.sh` normally runs it.

| Variable | Default | Meaning |
| --- | --- | --- |
| `RPLS` | None | The replays' zip. |
| `BINS` | None | The dumps' zip, with `NNNN.BIN` for `NNNN.rpl`. |
| `COUNT` | All | The first N replays in name order. |
| `NAMES` | All | These replays instead, without the extension, for example `0001,0002`. |
| `SHARD`, `SHARDS` | 0, 1 | Every `SHARDS`-th replay from `SHARD`, for parallel runs. |
| `PLUGINS` | Vanilla | `path`: runs the plugin code with nothing registered. |

### game/tools/sound_wav.gd

This diagnostic tool exercises the sound engine and drivers. It is not a check. It drives the COUN car at full throttle from tick 20, with the original's sound running. It writes what it plays and what it sends to the card. It exits 2 when the sound driver does not load. `run_tests.sh` does not run it.

| Variable | Default | Meaning |
| --- | --- | --- |
| `TRACK` | The game's `DEFAULT.TRK` | A file in `tracks/`. |
| `TICKS` | 200 | The ticks to drive. |
| `OUT` | None | Writes what it plays to this WAV file. |
| `PORTS` | None | Writes every byte sent to the card to this file, one `sample port value` line each. |
| `BACKEND` | `native` | `native` or `gd`: the machine that the sound runs in. Both must write the same `PORTS` file. |
| `CARD` | `ad` | `ad` for the AdLib, `mt` for the MT-32. |
| `CRASH` | None | Crashes the car at this tick. |
| `STEER` | None | Adds these input bits from tick 60. |
| `HIT` | None | A wall hit at this tick, and a hard landing 40 ticks later. |
| `SONG` | None | `TITL`, `SLCT`, `VICT`, or `OVER`: also plays that menu song from the start. |

### game/tools/test_aero.gd

This test runs the original's `setup_aero_trackdata` on the `simd` chunk of every car file in the game folder. It does this for the player's table and for the opponent's. It compares the 64 words with `CarData.aero_table`.

### game/tools/test_bad_files.gd

This test feeds damaged files to the game's file readers: truncated copies of the game's files, and random bytes. The readers include these:

- packed files and resource archives
- sidecars, settings, and plugin manifests
- high scores, replays, and tracks
- fonts, sprites, shapes, and the windscreen crack
- the sound drivers and `Inflate`

Each case must return within its time limit without an error. Some inputs must be refused and some must be read. An MT-32 card with a damaged driver, and one with no ROMs, must fall back to the AdLib.

The test prints each case before it runs, so after a hang the last case printed is the one that hung. When a reader logs an error, the test skips that reader's other cases.

| Variable | Default | Meaning |
| --- | --- | --- |
| `CASES` | 200 | The random buffers per reader. |
| `SEED` | 1 | The random seed. |

### game/tools/test_attacks.gd

This test builds hostile files in a temporary folder. The game must refuse each one with a message, without an error or a crash. Good files built beside them must still read. The cases include these:

- plugin manifests, `.pck` archives, and zips
- packed game files and sidecars that cost too much memory or time
- symbolic links where the game writes or removes a file
- sound files too big for the sound memory, and drivers stuck in a loop or reading outside their memory
- flags taken from a recording
- settings files, long texts, and hostile calls into the plugin API

It also plays songs on both sound machines. They must write the same card ports, and a song's fade must end by the frame clock.

A hostile input that both tests use runs in `test_bad_files.gd` only. Both tests use the 10-second limit of `test_bad_files.gd` to catch a hang. A damaged sound driver gets 30 seconds, because its step cap alone takes about 10 seconds.

Both tests check that a hostile input costs no more than a benign one. They count the reader's work instead of timing it, so a busy machine cannot fail them. `Pack`, `PackLayout`, `Inflate`, `SettingsText`, `ReplayFile` and `EvalScreen` count their loop steps in `steps`. The test runs the reader on the hostile input, then on a benign input of the same size. The hostile input may take at most `HostileFiles.STEP_FACTOR` (4) times the benign input's steps. For a replay's action names, the benign input is a list of 63 names, the most a replay keeps. The tests unpack with `Pack.unpack_gd`, and `test_pack.gd` checks that `NativePack` gives the same bytes.

### game/tools/test_camera_diff.gd

This test runs the original's camera code beside `CameraRig` on a scripted drive on `DEFAULT.TRK`. It compares them tick by tick. The original's code is `sub_2298C`, and the camera part of `update_frame` for modes 1 to 3. It stops at the first engine or script error.

### game/tools/test_core.gd

This test checks core code that needs no plugin: timed and lasting car scales, the car's rumble, controller rumble profiles, the scenery's drawings on `DEFAULT.TRK`, and the default bindings of the circle button. The rumble cases test rules, not strengths. Each kind rumbles and goes quiet when switched off, a crash stops all rumble, a wall beats grass, and a landing lasts `LANDING_TICKS`. A profile's dead zone gives 0 and its gain scales the output. The test stops at the first failed case.

It needs `DEFAULT.TRK` in `STUNTS_DIR` for the drawings case and reads no other environment variables.

### game/tools/test_guide_diff.gd

This test compares `TrackGuide.tail` with the tail of the original's `player_op`, tick by tick. It runs these drives:

1. A scripted drive.
2. An autopilot that does laps.
3. The same autopilot, with the start heading reversed.
4. Random drives from random places and headings near the start line.

The cases it counts are `arrow left`, `arrow right`, `wrong way`, `penalty`, `show penalty`, `crossing`, `finish`, `45b=1`, `45b=2`, and `no path`. On `DEFAULT.TRK`, every case must come up. On other tracks, only the cases in `NEED` must come up. The test stops at the first engine or script error.

| Variable | Default | Meaning |
| --- | --- | --- |
| `TRACK` | The game's `DEFAULT.TRK` | A file in `tracks/`. |
| `NEED` | None | With `TRACK`: cases that the run must reach, or it fails, for example `crossing,penalty`. |
| `RANDOM` | 40 | The number of random drives. |
| `SHOW` | 10 | The differences printed. |
| `DEBUG` | Not set | When set, prints the autopilot's progress and crashes. |

### game/tools/test_leaks.gd

This test runs the same race and the 3D intro's drive several times. It loads the files afresh each round. It fails when the engine's object count after the last round is above the count after the second round.

| Variable | Default | Meaning |
| --- | --- | --- |
| `ROUNDS` | 6 | The rounds, at least 3. |
| `TICKS` | 600 | The ticks of each race and intro. |
| `OPP` | 1 | The opponent driver, or 0 for none. |

### game/tools/test_opponent_diff.gd

This test compares `CarSim.opponent_op` with the original's `opponent_op` after every tick. Each driver runs twice:

- In the `chase` drive, the player chases the opponent.
- In the `alone` drive, the opponent races alone while the player waits at the start.

The cases it counts are `near 1`, `near 2`, `contact`, `car crash`, `finish`, `new piece`, `lap`, `braking`, and `shift`. Without `NEED`, the test only lists the cases that never came up. The test stops at the first engine or script error.

| Variable | Default | Meaning |
| --- | --- | --- |
| `TRACK` | The game's `DEFAULT.TRK` | A file in `tracks/`. |
| `MODE` | Both drives | `chase` or `alone`: one drive only. `intro`: the 3D intro's drive instead. |
| `OPP` | All drivers | These drivers, for example `1,2`. |
| `TICKS` | 3000 | The ticks per drive. |
| `FROM` | 0 | Compares from this tick on. Before it, only the port runs, which is much faster. |
| `NEED` | None | Cases that the run must reach, or it fails, for example `near 1,contact`. |
| `SHOW` | 10 | The differences printed. |
| `FPS` | 20 | The race's frames per second. |
| `RPL` | None | A replay's drive instead, as a path or a name in the game folder. It compares the player's `update_car_speed`, `upd_statef20_from_steer_input`, and `update_grip`. |

### game/tools/test_physics_diff.gd

This test compares CarSim's wheel move and object hits with the original's `update_player_state` after every tick. By default, it runs a scripted drive from the start line. The variables below choose other drives. The test stops at the first engine or script error.

For a stopped car, the original's routine reads wheel angles that earlier calls left on the stack. The test writes the angles that the port used into that stack slot, so both routines read the same values.

The cases it counts are `moved`, `crash`, `opponent crash`, `contact`, `five passes`, and `stale angle`. `stale angle` counts the ticks where a stopped car used those leftover angles. Without `NEED`, the test only prints the counts. With `ELEMENTS` or `TERRAIN`, each element or terrain id must reach every case in `NEED`.

| Variable | Default | Meaning |
| --- | --- | --- |
| `TRACK` | The game's `DEFAULT.TRK` | A file in `tracks/`. |
| `SCRIPT` | A built-in drive | The scripted drive's inputs, as `ticks:input,...`. Input bits: 1 accelerate, 2 brake, 4 right, 8 left. |
| `SHOW` | 10 | The differences printed in full. |
| `NEED` | None | Cases that the run must reach, or it fails, for example `moved,crash`. |
| `OPP` | None | Driver N races too, in the same car, to test the car against car collision. The player chases the opponent. |
| `TICKS` | 3000 | With `OPP`: the ticks of the chase. |
| `RPL` | None | A replay's drive, as a path or a name in the game folder. |
| `FROM` | 0 | With `RPL`: compares only from this tick on. |
| `RANDOM` | None | Random throttle, brake, and steering from the start line, for this many ticks. |
| `SEED` | 1 | With `RANDOM`: the random seed. |
| `EXTRA` | Not set | When set, drives into the start gate posts, every warning sign, and the map edges. |
| `ONLY` | All | With `EXTRA`: only the drives whose labels contain this text. |
| `VERBOSE` | Not set | With `EXTRA`: prints the end of every drive. |
| `ELEMENTS` | None | `all`, or element ids such as `64,65`. Each element alone on an empty map, driven into from four directions. |
| `TERRAIN` | None | `all`, or one terrain id. The same, for each terrain id under every item in `TERRAIN_ITEMS`. |
| `QUARTERS` | All four | With `ELEMENTS` or `TERRAIN`: the directions, for example `0,2`. |
| `LANES` | `0,-150,150,-300,300,-450,450` | With `ELEMENTS` or `TERRAIN`: the sideways offsets in units. |
| `SPEED` | 60 | With `ELEMENTS` or `TERRAIN`: the speed in mph. |
| `TERRAIN_ITEMS` | `0,4,5` | With `TERRAIN`: the items to put on the terrain. |

### game/tools/test_pack.gd

This test unpacks the same inputs with `NativePack` and with `Pack.unpack_gd`, and both must give the same bytes. The inputs are every file in the game folder, truncated copies of the packed ones, random bytes, and the hostile inputs of `HostileFiles`. It also checks that the unpack caches give the same bytes as a fresh unpack, even after a caller writes to its input or to a result.

It fails when the native library has no `NativePack`. It needs the game folder in `STUNTS_DIR` and reads no other environment variables.

### game/tools/test_plugins.gd

This test checks the plugin API through a test plugin: each call, its refusals, and switching the plugin off. Once the plugin is off, nothing may still hold its id or its object. The search covers the host's hooks and services, `GameFiles`, and every registry in `PluginHost.owner_registries`, the same list that switching off clears. The test also switches each example in `docs/plugin_examples/` on and off.

It needs the game folder in `STUNTS_DIR`. Without it, the file and race checks fail. It reads no other environment variables.

### game/tools/test_shipped_plugins.gd

This test switches each of the game's own plugins off, on, and off again. Then it runs the cases that need a given plugin. Once a plugin is off, nothing may name or reach it.

It exits 2 when it finds no plugin or a plugin does not load. When `STUNTS_DIR` holds a game folder, the test opens it for all plugins.

| Variable | Default | Meaning |
| --- | --- | --- |
| `ONLY_PLUGINS` | All | Only these plugins, for example `minimap,path_indicator`, and only the cases whose plugins are all named. |

`run_tests.sh` does not pass `ONLY_PLUGINS` into its container. To use it, run the tool with the headless command.

### game/tools/test_vm.gd

This test checks BtoVm itself:

- It tests the instructions in its case list, and every conditional jump, against the 8086 rules.
- It checks the opcode numbers against `BtoData.OPS`.
- It tests the native maths helpers against the original's code.
- It scans the program for jumps on flags that the VM does not model.

| Variable | Default | Meaning |
| --- | --- | --- |
| `VM` | Not set | `native`: runs the instruction and jump checks in the C++ interpreter. It also compares its maths helpers with those of BtoVm. It runs the track routines through BtoVm and through NativeTrack and compares their results and memory. |
