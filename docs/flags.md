# Command-line flags

Flags go after `--`: `stunts -- --name=value` or `--name` (true). Parsing is in
`game/view/launch_flags.gd`; the title-or-race decision is in `game/main.gd`.

A relative path given to a flag that names a file or folder (`LaunchFlags.PATH_FLAGS`) is taken from
the folder the game was started in (`PWD`), not from the executable's folder.

The flags marked *debug* are in `Debug.DEBUG_FLAGS`. A release build drops them.

## Player flags

| Flag | Meaning |
|---|---|
| `--data-dir=PATH` | The original Stunts folder (the one with `GAME1.P3S`). The `STUNTS_DIR` environment variable does the same. Required. |
| `--sound=ad\|mt` | The original's `/s` switch: AdLib (`ad`) or MT-32 (`mt`). The MT-32 needs its ROMs in `roms/`, in the project root or beside the executable. |
| `--window=WxH` | *Debug.* A normal window of that size instead of the maximized one. |

With no flags other than `--data-dir`, `--window`, `--sound`, `--settings`, `--plugins-dir`, `--rpl`,
`--rpl-play` and `--input-script`, the game starts at the title. Any other flag starts a race at once
(the direct race).

## Settings and plugins

| Flag | Meaning |
|---|---|
| `--settings=PATH` | Read and write that settings file instead of `user://settings.cfg`. |
| `--plugins-dir=PATH` | Load plugins from that folder and the game's own `res://plugins/`, instead of `plugins/` beside the executable and `user://plugins/`. |

On the way to the title, `--sound` and `--window` override the saved sound card and window for that
launch only. The direct race reads no settings file and loads no plugins.

## Scripted launches

A launch is scripted when it has `--input-script`, `--rpl` or `--rpl-play`, when Godot gets
`--write-movie` or `--fixed-fps`, or when it runs headless. A scripted launch uses the default
settings in memory only, takes no game controller and loads no plugins, unless `--settings` or
`--plugins-dir` is given; plugins it does load keep their data in a temporary folder. So
`tools/input.sh` and `tools/render_check.sh` never depend on the user's settings or plugins.

| Flag | Meaning |
|---|---|
| `--input-script=FILE` | *Debug.* Keyboard and mouse input from a command file (`game/input_script.gd`), driven by `tools/input.sh start\|send\|stop`. |
| `--rpl=FILE` | *Debug.* Opens that replay as Load Replay does. |
| `--rpl-play` | With `--rpl`: plays the replay from its start at once. |

### Input script commands

The game follows the file while it runs, so lines added later run too, until `quit`. After each
line it writes the number of lines run so far to `FILE.ack`, which `tools/input.sh` waits on. Each
command, `log` text and error goes to `FILE.log` at once.

One command per line; `#` starts a comment. Times are milliseconds of frame time (fixed with
`--fixed-fps`). Key names are Godot's: `Up`, `Enter`, `Escape`, `Space`, `F1`, `A`, `Shift`, and so on.

| Command | Action |
|---|---|
| `key NAME [MS]` | Press and release (held MS, default 100). |
| `down NAME`, `up NAME` | Hold or release a key. |
| `type TEXT` | Type the characters of TEXT, one per frame. |
| `mouse X Y` | Move the pointer to pixel X Y of the original's 320x200 screen. |
| `mouse_px X Y` | Move the pointer to window pixel X Y. |
| `click [left\|right] [X Y] [MS]` | Move to X Y (320x200 pixels), press and release (held MS, default 100). |
| `mouse_down [left\|right]`, `mouse_up [left\|right]` | Hold or release a button. |
| `wait MS`, `frames N` | Let time pass. |
| `shot FILE` | Save the window's picture (PNG) after the next frame is drawn. |
| `log TEXT` | Write TEXT to `FILE.log`. |
| `quit` | End the program. |

## Race flags

These start the direct race. The menus also pass them to a race they start.

| Flag | Meaning |
|---|---|
| `--track=PATH` | The track file. Default: `DEFAULT.TRK` in the data folder. |
| `--car=ID` | The player's car, for example `COUN` (the default). |
| `--paint=N` | The player's paint. Default 0. |
| `--transmission=0\|1` | 0 is manual, 1 automatic (the default). |
| `--opponent=N` | The opponent `OPPn.PRE`/`OPPn.RES`. From the command line, debug builds only. |
| `--opp-car=ID` | The opponent's car. Default: the player's car. |
| `--opp-paint=N` | The opponent's paint. Default: the player's paint flipped, when the car has two. |
| `--human-opponent` | A plugin drives the opponent's car as a second player (`Race.human_opponent`). |

## Debug flags

All of these are *debug*.

| Flag | Meaning |
|---|---|
| `--free` | Free camera, no car. |
| `--labels` | The hex id and shape name over every element (`T..` for terrain). No car. |
| `--camera=N` | The starting camera mode, 0 to 3. |
| `--dash=0` | Starts with the dashboard off. |
| `--no-intro` | Skips the start intro. |
| `--place=X,ROW,DEG` | Starts racing at once on tile X, item row ROW, heading DEG degrees (0 is north, positive turns left). |
| `--near=N` | The camera's near plane (default 0.5). |
| `--cloud-random=N` | Seeds the cloud placement, to see the same clouds again. |
| `--soundboard` | The race's sounds and the menus' songs outside the game, in place of the race. |
| `--record=FILE` | Writes the session's flags, input changes per tick and events to FILE when the race ends. |
| `--replay=FILE` | Plays a `--record` file back. Its flags apply unless given again. |

### Pictures

| Flag | Meaning |
|---|---|
| `--cams="X,H,ROW,YAW,PITCH[,ROLL];..." --out=DIR` | Saves `cam_NN.png` per camera. X and ROW are in tiles (ROW is the item file row); H is in world units (a tile is 10.24; 1 to 4 is near the ground); angles are radians (pitch -1.5708 looks down). |
| `--drive-shots=T1,T2,... --input=BITS --out=DIR` | Runs the simulation with fixed input and saves `drive_NN.png` at each tick. BITS: 1 accelerate, 2 brake, 4 right, 8 left (default 1). |
| `--crash-at=TICK` | With `--drive-shots`: forces a crash at that tick. `--crash-kind=2` makes it a water crash (default 1). |
| `--sequence=DIR` | 16 frames orbiting the default track's hill, plus `sheet.png`. |
| `--gallery=DIR` | With `--track=tracks/gallery_empty.trk`: every shape and car from a fixed camera set, in a 1280x720 window, for `tools/gallery.py`. Environment: `GALLERY_ONLY=NAME`, `GALLERY_KIND=shapes\|cars`, `GALLERY_SHARD=I/N` (assets I, I+N, ...; I from 1), `GALLERY_VIEWS=a,b` (cars only in those views, straight, no brake). |

### Recording a video

```sh
stunts --write-movie scratch/x.avi --fixed-fps 60 -- --replay=scratch/x.txt
```

This records 3 frames per tick; the file is large, so delete it after cutting frames. Movie Maker
records at `project.godot`'s window size override, 1920x1440, whatever the window. For another
size, put an `override.cfg` beside the executable that sets `[display]`
`window/size/window_width_override` and `window/size/window_height_override`.
