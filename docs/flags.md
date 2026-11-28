# Command-line flags

Flags go after `--`, as `stunts -- --name=value`, or `--name` for true. `LaunchFlags.read` reads
them for both launches. `game/main.gd` decides from them whether to go to the title or to the
direct race, and `LaunchFlags.parse` gives the direct race its flags.

## Debug flags in a release build

The flags marked *debug* work only in a debug build (`Debug.ENABLED`). Most of them are in
`Debug.DEBUG_FLAGS`, which `LaunchFlags.parse` drops in a release build. `--rpl` and `--rpl-play`
are not in that list, but `game/main.gd` reads them only when `Debug.ENABLED` is true.

In a release build, a debug flag that is not one of the title flags still starts the direct race.
The race then ignores the flag.

## Relative paths

`LaunchFlags.PATH_FLAGS` lists the flags that name a file or a folder. A relative path given to one
of them starts at the folder the game was started in (`PWD`), not at the executable's folder. This
holds for the direct race and for a launch to the title. Without `PWD` in the environment, the game
keeps the path as given, and Godot reads it from the executable's folder.

## Title or direct race

The game starts at the title when it gets only these flags: `--data-dir`, `--window`, `--sound`,
`--settings`, `--plugins-dir`, `--record`, `--rpl`, `--rpl-play` and `--input-script`. Any other flag starts a
race at once, the direct race. The direct race reads no settings file and loads no plugins.

## Player flags

| Flag | Meaning |
|---|---|
| `--data-dir=PATH` | The original Stunts folder, the one with `GAME1.P3S`. The `STUNTS_DIR` environment variable does the same. Without either, the game uses `stunts/` beside the executable, or beside the `.AppImage` file. |
| `--sound=ad\|mt` | The original's `/s` switch: AdLib (`ad`) or MT-32 (`mt`). The MT-32 needs its ROMs in `roms/`, in the project root or beside the executable or the `.AppImage` file. Without them the game uses the AdLib. |
| `--window=WxH` | *Debug.* A normal window of that size instead of the saved window. |

On the way to the title, `--sound` and `--window` override the saved sound card and window for that
launch only.

## Settings and plugins

| Flag | Meaning |
|---|---|
| `--settings=PATH` | Read and write that settings file instead of `user://settings.cfg`. |
| `--plugins-dir=PATH` | Load plugins from that folder and the game's own `res://plugins/`, instead of `plugins/` beside the executable and `user://plugins/`. |

## Scripted launches

A launch is scripted in these cases:

- It has `--input-script`, `--rpl` or `--rpl-play`, in a debug build.
- Godot gets `--write-movie` or `--fixed-fps`.
- It runs headless.

A scripted launch works as follows:

- Without `--settings`, it uses the default settings, in memory only.
- Without `--plugins-dir`, it loads no plugins.
- The plugins that it loads keep their data in a temporary folder.
- It takes no game controller.

So `tools/input.sh` and `tools/render_check.sh` never depend on the user's settings or plugins.

| Flag | Meaning |
|---|---|
| `--input-script=FILE` | *Debug.* Keyboard and mouse input from a command file (`game/input_script.gd`). `tools/input.sh start`, `send` and `stop` drive it. |
| `--rpl=FILE` | *Debug.* Opens that replay as Load Replay does. |
| `--rpl-play` | *Debug.* With `--rpl`: plays the replay from its start at once. |

### Input script commands

The game follows the file while it runs, so lines added later also run, until `quit`. After each
line, the game writes the number of lines run so far to `FILE.ack`. `tools/input.sh` waits on that
file. Each command, `log` text and error goes to `FILE.log` at once.

The file has one command per line, and `#` starts a comment. Times are milliseconds of frame time,
which `--fixed-fps` fixes. Key names are Godot's, for example `Up`, `Enter`, `Escape`, `Space`,
`F1`, `A` and `Shift`.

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
| `shot FILE` | Save the window's picture as PNG after the next frame is drawn. A relative FILE starts at `PWD`, as a path flag does. |
| `menu_shot FILE` | Save the menu screen as the original draws it, a 320x200 PNG with the pointer when it shows, after the next frame. Used by `tools/editor_compare`. |
| `log TEXT` | Write TEXT to `FILE.log`. |
| `quit` | End the program. |
| `close` | End the program as the window's close button does. The game frees the race first and stops every loop. |

## Race flags

These flags start the direct race. The menus start a race with the same flags, set from the menus'
choices.

| Flag | Meaning |
|---|---|
| `--track=PATH` | The track file. Default: `DEFAULT.TRK` in the data folder. |
| `--car=ID` | The player's car, for example `COUN`, the default. |
| `--paint=N` | The player's paint. Default 0. |
| `--transmission=0\|1` | 0 is manual, 1 automatic, the default. |
| `--opponent=N` | The opponent `OPPn.PRE` and `OPPn.RES`. On the command line, it works only in a debug build. |
| `--opp-car=ID` | The opponent's car. Default: the player's car. |
| `--opp-paint=N` | The opponent's paint. Default: the player's paint flipped, when the car has two paints. |
| `--human-opponent` | The opponent menu's second player: a plugin's opponent driver (`race.set_opponent_driver`) drives the opponent's car (`Race.human_opponent`). The direct race loads no plugins. |

## Debug flags

All of these flags are *debug*.

| Flag | Meaning |
|---|---|
| `--free` | Free camera, no car. |
| `--labels` | The hex id and shape name over every element, and `T` with the id for terrain. No car. |
| `--camera=N` | The starting camera mode, 0 to 3. |
| `--dash=0` | Starts with the dashboard off. |
| `--no-intro` | Skips the start intro. |
| `--place=X,ROW,DEG` | Starts racing at once at tile X and item row ROW, heading DEG degrees. 0 is north, and positive turns left. |
| `--near=N` | The near plane of the debug views without a car (`--free`, `--labels`, `--cams`, `--sequence`, and the shape pictures of `--gallery`). Default 0.5. The drive cameras and the gallery's car pictures set their own. |
| `--cloud-random=N` | Seeds the cloud placement, to see the same clouds again. |
| `--record=FILE` | Writes the session's flags, the input changes per tick, the plugin actions' bits and the events to FILE. Given alone, it records each race you drive from the menus, with the plugins on, and a later race overwrites the file. Given with other flags, it records the direct race. It writes every 20 ticks and when the race closes. A replay plays at most 72000 ticks and reports an error for a longer file. |
| `--replay=FILE` | Plays a `--record` file back. Only the file's race flags apply (track, car, paint, transmission, opponent flags, `--place`, `--camera`, `--dash`, `--no-intro`, `--cloud-random`), unless the command line gives them again. The game ignores its other flags with a warning, so a recording never sets a path or an output. |

### Picture flags

| Flag | Meaning |
|---|---|
| `--cams="X,H,ROW,YAW,PITCH[,ROLL];..." --out=DIR` | Saves `cam_NN.png` for each camera. X and ROW are in tiles, and ROW is the item file row. H is in world units: a tile is 10.24, and 1 to 4 is near the ground. Angles are radians, and a pitch of -1.5708 looks down. |
| `--drive-shots=T1,T2,... --input=BITS --out=DIR` | Runs the simulation with fixed input and saves `drive_NN.png` at each of those ticks. BITS: 1 accelerate, 2 brake, 4 right, 8 left. Default 1. |
| `--crash-at=TICK` | With `--drive-shots`: forces a crash at that tick. `--crash-kind=2` makes it a water crash. Default 1. |
| `--sequence=DIR` | Saves 16 frames, `frame_NN.png`, that orbit the default track's hill, and a contact sheet, `sheet.png`. |
| `--gallery=DIR` | With `--track=tracks/gallery_empty.trk`: every car and every shape from a fixed camera set, except the crash pieces, clouds, fragments and flat blocks that `Gallery.SKIP` lists, in a window of `Gallery.SIZE`, for `tools/gallery.py`. It also writes `DIR/ground_sky.txt` with the ground and sky colours. See the environment variables below. |

`--gallery` reads these environment variables:

- `GALLERY_ONLY=NAME`: only that asset.
- `GALLERY_KIND=shapes|cars`: only shapes or only cars.
- `GALLERY_SHARD=I/N`: assets I, I+N, I+2N and so on, with I from 1.
- `GALLERY_VIEWS=a,b`: cars only in those views, with the wheels straight and the brakes off.

### Recording a video

Godot's Movie Maker records a `--record` file as a video:

```sh
stunts --write-movie scratch/x.avi --fixed-fps 60 -- --replay=scratch/x.txt
```

The video has 3 frames per tick, and the file is large. Delete it after you cut the frames you need.
Movie Maker records at the window size override of `project.godot`, 1920x1440, whatever the window
is. For another size, put an `override.cfg` beside the executable that sets
`window/size/window_width_override` and `window/size/window_height_override` in `[display]`.
