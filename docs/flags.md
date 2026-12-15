# Command-line flags

Flags go after `--`, as `modern-stunts -- --name=value`. A flag given as `--name` alone is true. `LaunchFlags.read` reads them for both kinds of launch. `game/main.gd` decides from them whether to go to the title or straight to a race. `LaunchFlags.parse` gives that race its flags.

## Title or direct race

The game starts at the title when it gets only these flags:

- `--data-dir`, `--sound`, and `--window`
- `--settings` and `--plugins-dir`
- `--record`, `--rpl`, `--rpl-play`, `--input-script`, and `--remote-input`
- `--rumble-fd`

Any other flag starts a race at once, the direct race. The direct race reads no settings file and loads no plugins.

## Debug flags in a release build

The flags marked *debug* work only in a debug build (`Debug.ENABLED`). Most of them are in `Debug.DEBUG_FLAGS`, which `LaunchFlags.parse` drops in a release build. `--rpl` and `--rpl-play` are not in that list, but `game/main.gd` reads them only in a debug build.

In a release build, a debug flag that is not a title flag still starts the direct race. The race then ignores the flag.

## Relative paths

`LaunchFlags.PATH_FLAGS` lists the flags that name a file or a folder. A relative path given to one of them starts at the folder the game was started in (`PWD`), not at the executable's folder. This holds for the direct race and for a launch to the title. Without `PWD` in the environment, the game keeps the path as given, and Godot reads it from the executable's folder.

## Player flags

| Flag | Meaning |
|---|---|
| `--data-dir=PATH` | The original Stunts folder, the one with `GAME1.P3S`. The `STUNTS_DIR` environment variable does the same. Without either, the game uses the `stunts/` folder beside the executable, the `.AppImage` file, or the `.app`, then the folder kept in settings, then asks for one. The folder must hold Broderbund Stunts 1.1. |
| `--sound=ad\|mt` | The original's `/s` switch: AdLib (`ad`) or MT-32 (`mt`). The MT-32 needs its ROMs in `roms/` beside the game. It also needs the `MT15.DRV` version that the game translates. Without them, the game uses the AdLib. The direct race uses the AdLib unless this flag is given, and has no sound with `--out`. |
| `--window=WxH` | *Debug.* A normal window of that size instead of the saved window. |
| `--rumble-fd=N` | File number N is an open Linux input device whose motor only switches on and off, such as a handheld's. The game pulses it with player 1's rumble. The PortMaster launcher opens the device and passes this flag, because Westonpack stops the game from opening the device itself. |

On the way to the title, `--sound` and `--window` override the saved sound card and window for that launch only.

## Settings and plugins

| Flag | Meaning |
|---|---|
| `--settings=PATH` | Read and write that settings file instead of `user://settings.cfg`. |
| `--plugins-dir=PATH` | Load plugins from that folder and the game's own `res://plugins/`, instead of `plugins/` beside the game. The plugins in that folder need no warning before they switch on, and they take their `default_on`. |

## Scripted launches

A launch is scripted in these cases:

- It has `--input-script`, `--rpl`, or `--rpl-play`, in a debug build.
- Godot gets `--write-movie` or `--fixed-fps`.
- It runs headless.

A scripted launch works as follows:

- Without `--settings`, it uses the default settings, in memory only.
- Without `--plugins-dir`, it loads no plugins.
- The plugins that it loads keep their data in a temporary folder.
- It takes no game controller.

As a result, `tools/input.sh` and `tools/render_check.sh` never depend on the user's settings or plugins.

| Flag | Meaning |
|---|---|
| `--input-script=FILE` | *Debug.* Keyboard and mouse input from a command file (`game/input_script.gd`). `tools/input.sh start`, `send`, and `stop` drive it. |
| `--remote-input=FILE` | *Debug.* The same commands from FILE, in a launch that stays normal: the user's settings, plugins and game controllers work as without it. For driving a played session from outside, such as a handheld over SSH. |
| `--rpl=FILE` | *Debug.* Opens that replay as Load Replay does. |
| `--rpl-play` | *Debug.* With `--rpl`: plays the replay from its start at once. |

### Input script commands

The game keeps reading the file while it runs, so lines added later also run. After each line, the game writes the number of lines run so far to `FILE.ack`. `tools/input.sh` waits on that file. Each command, `log` text, and error goes to `FILE.log` at once.

The file has one command per line, and `#` starts a comment. Times are milliseconds of frame time, which `--fixed-fps` fixes. When `screen` or `changed` waits more than 60 seconds of real time, the game logs an error and quits with exit code 1. Key names are Godot's, for example `Up`, `Enter`, `Escape`, `Space`, `F1`, `A`, and `Shift`.

| Command | Action |
|---|---|
| `key NAME [MS]` | Press and release the key. It is held MS milliseconds, default 100. |
| `down NAME`, `up NAME` | Hold or release a key. |
| `type TEXT` | Type the characters of TEXT. Each key is down for one frame and up for the next. |
| `mouse X Y` | Move the pointer to pixel X Y of the original's 320x200 screen. |
| `mouse_px X Y` | Move the pointer to window pixel X Y. |
| `click [left\|right] [X Y] [MS]` | Move to X Y (320x200 pixels), then press and release. The button is held MS milliseconds, default 100. |
| `mouse_down [left\|right]`, `mouse_up [left\|right]` | Hold or release a button. |
| `wait MS`, `frames N` | Let time pass. |
| `screen ID` | Wait until ID waits for input with its picture drawn: `prod`, `titl`, `main_menu`, a screen id such as `options` (`Menus.screens`), or `race`, a race from the menus that takes Escape. |
| `changed` | Wait until the window's picture differs from the last `shot`. |
| `shot FILE` | Save the window's picture as PNG after the next frame is drawn. A relative FILE starts at `PWD`, as a path flag does. |
| `menu_shot FILE` | Save the menu screen as the original draws it, a 320x200 PNG with the pointer when it shows, after the next frame. `tools/editor_compare` uses it. |
| `log TEXT` | Write TEXT to `FILE.log`. |
| `quit` | End the program. |
| `close` | End the program as the window's close button does. The game frees the race first and stops every loop. |

## Race flags

These flags start the direct race. The menus start a race with the same flags, set from the menus' choices.

| Flag | Meaning |
|---|---|
| `--track=PATH` | The track file. Default: `DEFAULT.TRK` in the data folder. |
| `--car=ID` | The player's car, for example `COUN`, the default. |
| `--paint=N` | The player's paint. Default 0. |
| `--transmission=0\|1` | 0 is manual, and 1 is automatic, the default. |
| `--opponent=N` | The opponent from `OPPn.RES`, or from `OPPn.PRE` when there is no `OPPn.RES`. On the command line, it works only in a debug build. |
| `--opp-car=ID` | The opponent's car. Default: the player's car. |
| `--opp-paint=N` | The opponent's paint. Default: the player's paint with its low bit flipped when the car has more than one paint, else 0. |
| `--opp-transmission=0\|1` | The opponent's gearbox when a player drives it: 0 is manual, and 1 is automatic, the default. The game's own opponent always drives an automatic. |
| `--human-opponent` | A plugin's opponent driver (`race.set_opponent_driver`) drives the opponent's car, as with the opponent menu's second player (`Race.human_opponent`). The direct race loads no plugins. |

## Debug flags

All of these flags are *debug*.

| Flag | Meaning |
|---|---|
| `--free` | Free camera, no car. |
| `--labels` | The hex id and shape name over every element, and `T` with the hex id and shape name over every terrain tile that is not flat. No car. |
| `--camera=N` | The starting camera mode, 0 to 3. |
| `--dash=0` | Starts with the dashboard off. |
| `--no-intro` | Skips the start intro. |
| `--place=X,ROW,DEG` | Starts racing at once at tile X and item row ROW, heading DEG degrees. X and ROW may be fractions: 3.5 is the middle of tile 3. A heading of 0 is north, and positive turns left. |
| `--near=N` | The near plane of the debug views without a car (`--free`, `--labels`, `--cams`, `--sequence`, and the shape pictures of `--gallery`). Default 0.5. The drive cameras and the gallery's car pictures set their own. |
| `--cloud-random=N` | Seeds the cloud placement, to see the same clouds again. |
| `--record=FILE` | Writes the session's flags, the input changes per tick, the plugin actions' bits, and the events to FILE. See [Recording a session](#recording-a-session). |
| `--replay=FILE` | Plays a `--record` file back. See [Recording a session](#recording-a-session). |
| `--perf-log` | Prints the frame rate to the log once a second. Each line also gives the average frame time, the slowest frame's process time, the main window's rendering time on the CPU and the GPU, the time spent running game code and the time spent drawing and waiting for the screen, and the draw calls, objects, and primitives per frame in every viewport. Godot can't time the GPU on OpenGL ES, so there the line says so. The first line names the GPU and gives the window's size. |

### Recording a session

`--record` works in two ways:

- Given alone, it records each race you drive from the menus, with the plugins on. A later race overwrites the file.
- Given with other flags, it records the direct race.

It writes the file every 20 ticks and when the race closes. A replay plays at most 72000 ticks and reports an error for a longer file.

`--replay` takes only the file's race flags, unless the command line gives them again:

- `--track`, `--car`, `--paint`, and `--transmission`
- `--opponent`, `--opp-car`, `--opp-paint`, `--opp-transmission`, and `--human-opponent`
- `--place`, `--camera`, `--dash`, `--no-intro`, and `--cloud-random`

The game ignores the file's other flags with a warning, so a recording never sets a path or an output.

### Picture flags

| Flag | Meaning |
|---|---|
| `--cams="X,H,ROW,YAW,PITCH[,ROLL];..." --out=DIR` | Saves `cam_NN.png` for each camera. X and ROW are in tiles, and ROW is the item row. H is in Godot units, where a tile is 10.24, and 1 to 4 is near the ground. Angles are radians, and a pitch of -1.5708 looks down. |
| `--drive-shots=T1,T2,... --input=BITS --out=DIR` | Runs the simulation with fixed input and saves `drive_NN.png` at each of those ticks. BITS: 1 accelerate, 2 brake, 4 right, 8 left, 16 shift up, and 32 shift down. BITS defaults to 1. |
| `--crash-at=TICK` | With `--drive-shots`: forces a crash at that tick. `--crash-kind=N` picks the kind: 1, the default, is a crash, and 2 is a water crash. |
| `--sequence=DIR` | Saves 16 frames, `frame_NN.png`, that orbit a fixed point, the hill on the default track. It also saves a contact sheet, `sheet.png`. |
| `--gallery=DIR` | Pictures of every car and every shape from a fixed camera set, for `tools/gallery.py`. Use it with `--track=tracks/gallery_empty.trk`. See [Gallery](#gallery). |

### Gallery

`--gallery` draws in a window of `Gallery.SIZE`. It leaves out the crash pieces, clouds, fragments, and flat blocks that `Gallery.SKIP` lists. It also writes `DIR/ground_sky.txt` with the ground and sky colors.

It reads these environment variables:

| Variable | Meaning |
|---|---|
| `GALLERY_ONLY=NAME` | Only that asset. |
| `GALLERY_KIND=shapes\|cars` | Only shapes or only cars. |
| `GALLERY_SHARD=I/N` | Assets I, I+N, I+2N, and so on, with I from 1. |
| `GALLERY_VIEWS=a,b` | Cars only in those views, with the wheels straight and the brakes off. |

### Recording a video

Godot's Movie Maker records a `--record` file as a video:

```sh
modern-stunts --write-movie scratch/x.avi --fixed-fps 60 -- --replay=scratch/x.txt
```

The video has 3 frames per tick, and the file is large. Delete it after you cut the frames you need.

Movie Maker records at the window size override of `project.godot`, 1920x1440, whatever the window is. For another size, put an `override.cfg` beside the executable. In its `[display]` section, set `window/size/window_width_override` and `window/size/window_height_override`.
