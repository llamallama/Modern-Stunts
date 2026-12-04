Covers: game/modding/api/files_api.gd, game/modding/api/game_files_api.gd (add_file, add_chunk, read_bytes, load_res), game/modding/api/api_group.gd (name_problem), game/modding/stunts_plugin.gd (provide, service, has_plugin, log_*, fail), game/sim/game_files.gd, game/modding/plugin_host.gd (services, data folders), game/sim/bto_vm.gd (polar_angle), game/sim/coplanar.gd, game/sim/material_colors.gd, game/sim/shape_mesh.gd, game/sim/shape.gd (is_polygon, PRIM_FLAG_*, prims, verts), game/sim/stunts_sprite.gd (parse, TRANSPARENT, members), game/sim/res_file.gd (chunks), game/menu/bitmap8.gd (put_shape_transparent, put_transparent_at), game/sim/track.gd (SIZE), game/sim/track_map.gd (SIZE, TILE, ROAD, ICE), game/sim/track_guide.gd (NONE), game/sim/track_mesh.gd (the depth and width constants, triangulate, snap_marking, material_of), game/view/track_scenery.gd (ANIMATED_PAINT), game/sim/game_font.gd (format_time, pad_int), game/sim/car_sim.gd (INPUT_*, Z_OFFSET), game/track_view.gd (TILE), game/modding/view_registry.gd (layer_bit, LAYER_*, MENU_VIEW, original_rect), game/modding/car_paint.gd (FIRST_NEW), game/input/controllers.gd (RUMBLE_KINDS), game/menu/controls_menu.gd (rumble_sample, edit, fit), game/menu/eval_screen.gd (outcome_of, time_texts, stat_texts), game/modding/binding_source.gd, game/sim/dashboard.gd (update, car), game/view/hud.gd (finish_at_once), game/next_frame.gd

# Data files and services

## File names

No call takes or returns a file path. Each call takes a name relative to one place: the plugin's
folder, its data folder, the music folder, or the game folder.

The game refuses these names, with a warning:

| Name | Example |
|---|---|
| Empty | `""` |
| Starts with a slash | `/tips.txt` |
| Starts with a scheme | `res://tips.txt` |
| Holds a backslash | `sounds\bell.wav` |
| Has a `.` or `..` part | `../other/tips.txt` |

A folder name may be `""`, which is the top folder.

## A plugin's own files

Godot does not import a plugin's files, because a plugin is a plain folder or an archive. So `load()`
cannot read them. The `files` group reads them by name instead.

Each read call takes `where`. It is one of three places:

| `where` | Place |
|---|---|
| `FilesApi.OWN` (the default) | The plugin's own folder, read-only |
| `FilesApi.DATA` | The plugin's data folder ([below](#the-plugins-data-folder)) |
| `FilesApi.MUSIC` | The player's `music/` folder beside the game, read-only. Only `has`, `list`, and `load_sound` take it. Feature `music_folder`. |

### Read calls

| Call | Returns |
|---|---|
| `has(name, where)` | True when the file exists |
| `list(folder := "", where)` | The names of the files in the folder. Subfolders and names the game would refuse are left out. |
| `read_bytes(name, where)` | A `PackedByteArray` |
| `read_text(name, where)` | The file as UTF-8 text |
| `load_image(name, where)` | An `Image` from `.png`, `.jpg`, `.jpeg`, `.webp`, `.bmp`, `.tga`, `.svg`, or `.ktx` |
| `load_sprite(name, where, x := 0, y := 0)` | A `StuntsSprite` at x, y, for the menus' pictures and the editor's icons |
| `load_sound(name, where, loop := false)` | An `AudioStream` from `.wav`, `.ogg` (Vorbis), or `.mp3`. With `loop`, it loops from its start. The call refuses a file over `MAX_SOUND_BYTES` (256 MB). |
| `load_scene(name, where)` | A new node tree from a `.gltf` (with its files beside it) or a `.glb`. Give it to `views.add_node`. |
| `load_script(name)` | One of the plugin's own `.gd` scripts as a `GDScript`, for code picked at run time. It reads only the plugin's own folder. |

`load_sprite` puts the image in the game's palette. Each pixel takes the nearest of the palette's
first 255 colors. A pixel below half alpha becomes transparent.

### When a read fails

A read fails for a bad name, a missing file, or a file that it cannot decode. A failed read logs one
warning with the plugin's id and returns an empty value:

| Call | Returns |
|---|---|
| `read_bytes` | An empty array |
| `read_text` | `""` |
| Each `load_` call | null |

`has` and `list` log no warning for a missing file or folder.

### JSON and textures

The group has no JSON or texture call. Use Godot's own classes:

```gdscript
var data = JSON.parse_string(files.read_text("data.json"))
var texture := ImageTexture.create_from_image(files.load_image("icon.png"))
```

### Check files at load

A plugin can check its files only when it runs. So check what the plugin needs in `_plugin_loaded`.
When something is missing, call `fail(why)` ([lifecycle.md](lifecycle.md)). The Plugins page shows
`why`.

[docs/plugin_examples/files/](../plugin_examples/files/) reads its tips from its own folder this way.

## The plugin's data folder

The data folder is `user://plugin_data/<id>/`. It holds what the plugin saves. The folder follows
these rules:

- The game makes it at the first write.
- It stays when the plugin is switched off.
- In a scripted launch, it is a temporary folder, removed at quit
  ([flags.md](../flags.md#scripted-launches)).

### Write calls

| Call | Does |
|---|---|
| `make_folder(folder)` | Makes a folder in the data folder |
| `write_bytes(name, bytes)` | Writes the bytes to a file in the data folder |
| `write_text(name, text)` | Writes the text as UTF-8 |

Each call returns true when it worked. `make_folder` also returns true when the folder exists already.
Each returns false, with a warning, for a bad name or a failed write.

### Read your data back

Read the files back with the read calls and `FilesApi.DATA`:

```gdscript
# docs/plugin_examples/files/main.gd, shortened
var next := 0
if files.has("next.txt", FilesApi.DATA):
	next = files.read_text("next.txt", FilesApi.DATA).to_int()
files.write_text("next.txt", str(next + 1))
```

Save whenever something changes, or in `_plugin_unloading`. For small values, use `settings` instead
([options.md](options.md)).

## Game file layers

The original's game folder holds shapes, pictures, texts, fonts, songs, cars, and drivers. Every read
of these files goes through the game file layers. A plugin can add layers to replace or add files.

### The levels

The levels stack. The game looks from the top down:

| Level | Order within the level |
|---|---|
| 1. The plugins' "above" layers | The last one added first |
| 2. The game folder itself | |
| 3. The `cars/` folders | |
| 4. The plugins' "below" layers | In load order |

### Add a layer

A plugin's layer is a folder, or files that the plugin gives from code:

| Source | Level |
|---|---|
| The `data` folders of `plugin.cfg` | Above |
| The `data_below` folders of `plugin.cfg` | Below |
| `game_files.add_file` and `game_files.add_chunk` | Above |

The game adds the `plugin.cfg` folders just before `_plugin_loaded`.

The layers stay while the plugin is on. They go when it is switched off or fails, with any cars they
gave ([cars.md](cars.md)).

### Files in a layer folder

A file in a layer folder stands for the game file of the same name. The name match ignores case, so
`CARNEWC.RES` and `sdmsel.pvs` both work.

- In an "above" layer, the file replaces the game folder's file.
- In a "below" layer, the file counts only when the game folder lacks it. Use a "below" layer for
  files that a player's game might not have.

### Single chunks

A subfolder named after a resource file holds single chunks of that file. Examples are `MAIN.RES/`
and `SDMSEL.PVS/`.

- Each chunk file is named by its chunk id. Any extension may follow. For example,
  `data/MAIN.RES/ewai.txt` is chunk `ewai` of `MAIN.RES`.
- A chunk file holds the unpacked bytes. A 2D shape holds its 16-byte header and its pixels. A text
  holds its characters without the closing 0.

[formats.md](../formats.md) has the layouts of resource files and 2D shapes.

### How the game builds a resource file

1. It takes the whole file from the highest level that has one.
2. It replaces chunks with those of the levels above that level.
3. It adds the chunks of the levels below that the file lacks.

### Limits of the layers

The layers have these limits:

- Fonts and songs are read as whole files only.
- Tracks, replays, and high scores do not go through the layers.
- The game never writes a layer's files into the game folder.

### The `game_files` calls

The game files are one flat set, so these calls also refuse a name with a `/`.

| Call | Does |
|---|---|
| `add_file(name, bytes)` | Gives a whole game file from code, above |
| `add_chunk(name, chunk, bytes)` | Gives one chunk of a resource file from code, above. `chunk` is four characters, such as `"edes"`. |
| `read_bytes(name)` | Returns the file as the levels give it now. It is empty when no level has the file. |
| `load_res(name)` | Returns a `ResFile` with the file's chunks as the levels give them now. It is null when no level has the file or the file does not parse. |

The car calls of `game_files` are in [cars.md](cars.md).

### Patch a game file

To patch a game file, read it, change the bytes, and give them back with `add_file`:

```gdscript
# game/plugins/quiet_intro/main.gd, shortened
var song := game_files.read_bytes(SONG)
# ... find the event at `at` ...
song[at + 2] = 0
game_files.add_file(SONG, song)
```

### Layers that change races

A layer can change the race data of the game folder or a `cars/` folder. That makes its plugin a
race plugin ([lifecycle.md](lifecycle.md#plugins-that-change-races)). The race data is:

- A car's `simd` chunk.
- The `wall` and `plan` chunks of `GAME.PRE`.
- A driver's files (`OPP<n>.RES` or `OPP<n>.PRE`).

A new car or a new driver does not make a race plugin.

## Services between plugins

A plugin can publish an object for other plugins by id:

```gdscript
provide("sample.greeter", self)            # the first plugin to provide an id keeps it
var greeter := service("sample.greeter")   # null when no plugin provides it
```

Services follow these rules:

- `provide` returns false, with a warning, when the id is taken.
- A service goes when its plugin is switched off or fails. So look it up each time you need it, and
  do not keep it.
- A plugin that cannot work without another plugin's service lists that plugin in `depends`
  ([plugin-cfg.md](plugin-cfg.md)).

`has_plugin(plugin_id, version := "")` returns true when that plugin is loaded and has not failed. With
a version, the loaded plugin must have that version.

## Logging

| Call | Goes to |
|---|---|
| `log_info(text)` | Godot's `print` |
| `log_warning(text)` | Godot's `push_warning` |
| `log_error(text)` | Godot's `push_error` |

Each call puts `[<id>] ` before the text. The log calls keep working after the plugin is switched
off.

The game's own messages about a plugin carry the same tag. So does the one warning that a refused
call logs:

- A group's call: `[<id>] <group>.<call>: <reason>`
- A call of the plugin object itself, such as `provide`: `[<id>] <call>: <reason>`

## Core helpers plugins may call

These core classes are public for plugins. The game keeps their names and signatures.

### Shapes and pictures

| Member | What it is |
|---|---|
| `StuntsShape.is_polygon(type)` | True for the primitive types 3 to 10, the polygons |
| `StuntsShape.PRIM_FLAG_TWOSIDED`, `PRIM_FLAG_ZBIAS` | The bits of a primitive's `flags` |
| `StuntsSprite.parse(bytes)` | A sprite from a 2D shape's bytes, such as a `ResFile` chunk |
| `StuntsSprite.TRANSPARENT` | The palette index that a sprite leaves undrawn, 0xFF |
| `MaterialColors.PALETTE_INDEX` | Each material's palette color |
| `MaterialColors.GROUND` | The material of the ground below the horizon |
| `MaterialColors.PATTERN` | Each material's dither flag |
| `MaterialColors.PATTERN_MASK` | Each material's 4x4 pixel mask, where 0 is invisible |
| `Coplanar.analyze(shape)` | The depth layer of each primitive, for polygons in one plane. Lines and points get 0. |
| `Coplanar.poly_normal(poly)` | A polygon's normal |
| `CarPaint.FIRST_NEW` | The first material past the original's 129. `game_files.add_colors` starts here ([cars.md](cars.md)). |

### Drawing to match the game

`TrackMesh` draws the track, and `ShapeMesh` draws cars and the start truck. Their depth values
differ. A shader uses the values of the mesh that it draws next to.

| Member | What it is |
|---|---|
| `TrackMesh.LAYER_DEPTH_PUSH`, `LAYER_DEPTH_BIAS` | The depth values that a shader matches to the drawn track |
| `TrackMesh.triangulate(poly)` | The triangle indices of a polygon's corners, given in shape units. Concave outlines come out as the original fills them. |
| `TrackMesh.snap_marking(shape, corners)` | A road marking's corners, in shape units, where the track draws them: on the surface under it |
| `TrackMesh.material_of(prim, paint)` | The material that a paint job gives a polygon, as the track draws it |
| `ShapeMesh.SCALE` | The original's units in Godot's, 0.01. Z is negated. |
| `ShapeMesh.LAYER_DEPTH_PUSH`, `LAYER_DEPTH_BIAS` | The depth values that a shader matches to the drawn shapes |
| `ShapeMesh.H_STRETCH` | The shader expression for the shapes' horizontal stretch |
| `ShapeMesh.horizontal_stretch(camera)` | That stretch as a number for a camera, for code that places a point on the screen |
| `ShapeMesh.plugin_colors` | The colors that plugins gave to materials past the original's list |
| `ShapeMesh.is_see_through(material)` | True for a dithered material with an empty mask, which is never drawn |

### The track and the world

| Member | What it is |
|---|---|
| `Track.SIZE`, `TrackMap.SIZE` | The tiles along one side of the track, 30 |
| `TrackMap.TILE` | The world units of one tile, 1024 |
| `TrackView.TILE` | The scene units of one tile, 10.24 |
| `TrackMap.ROAD`, `TrackMap.ICE` | Two of the original's surface types |
| `TrackGuide.NONE` | The piece number for no piece, -1 |
| `TrackScenery.ANIMATED_PAINT` | The paint job of animated track elements for each game frame, modulo 16 |
| `BtoVm.polar_angle(z, y)` | The original's angle of a vector, -512 to 512 on a 1024-unit circle. `& 0x3FF` gives 0 to 1023. |

### Cars and input

| Member | What it is |
|---|---|
| `CarSim.INPUT_ACCELERATE`, `INPUT_BRAKE` | Bits of the original's input byte |
| `CarSim.INPUT_STEER_RIGHT`, `INPUT_STEER_LEFT` | Bits of the original's input byte |
| `CarSim.INPUT_SHIFT_UP`, `INPUT_SHIFT_DOWN` | Bits of the original's input byte |
| `CarSim.Z_OFFSET` | What to add to a car's `position.z` for the original's Z |
| `Controllers.RUMBLE_KINDS` | The game's own rumble kinds and their names ([input.md](input.md#rumble)) |

The steering step is in [simulation.md](simulation.md#the-steering-step).

### Views

| Member | What it is |
|---|---|
| `ViewRegistry.layer_bit(layer)` | A render layer (1 to 20) as a cull mask or `layers` bit |
| `ViewRegistry.LAYER_CAR` | Car 0's render layer. Car 1 is on the next layer. |
| `ViewRegistry.LAYER_MOVING` | The render layer of crash pieces and the start truck |
| `ViewRegistry.LAYER_WARM_UP` | The render layer of the car copies and warm-up nodes that the race draws once as it loads. A camera that draws the picture leaves it out. |
| `ViewRegistry.LAYER_DEPTH` | A camera that sees this layer, but not layer 1, makes the drawings write the shading's depth color |
| `ViewRegistry.MENU_VIEW` | The `seat` of a car menu's frame. A race's views are 0 and 1. |
| `ViewRegistry.original_rect(size)` | Where the original's 320x200 picture lies in a view of that size |

### Menus and text

| Member | What it is |
|---|---|
| `ControlsMenu.rumble_sample(kind)` | The `[weak, strong, seconds]` that a Controls page plays for a rumble kind |
| `ControlsMenu.DEFAULT_SAMPLE` | The sample for a kind without one of its own |
| `ControlsMenu.edit(source)` | Shows a `BindingSource`'s pages |
| `ControlsMenu.fit(label)` | A label without the dialog's layout characters, cut to fit |
| `BindingSource` | The base of a plugin's own Controls pages ([input.md](input.md#a-controls-page-of-your-own)) |
| `EvalScreen.outcome_of(total, field_144)` | The results screen's outcome ([menus.md](menus.md#the-evaluation-screen)) |
| `EvalScreen.time_texts(t, fps, finish, penalty, suffix)` | The results screen's time lines |
| `EvalScreen.stat_texts(t, end_frame, stats)` | The results screen's statistics lines |
| `GameFont.format_time(frames, fps, fraction)` | The game's own text for a time |
| `GameFont.pad_int(value, width, zeros)` | The game's own text for a number |

### Frames

`await NextFrame.of(get_tree())` waits one frame. Use it for every frame wait. Once the game quits,
it never returns, so the plugin's loop stops.

## Members of passed types

Some calls give or take core objects. A plugin uses only these members of them.

| Type | Member | What it is |
|---|---|---|
| `StuntsSprite` | `width`, `height` | The size in pixels |
| `StuntsSprite` | `pixels` | The palette indexes |
| `StuntsSprite` | `hires` | A sharper `Image` at a whole multiple of the size, or null |
| `ResFile` | `chunks` | The chunks by id, each a `PackedByteArray` |
| `Bitmap8` | `put_shape_transparent(sprite)` | Draws a sprite at its own place, leaving `TRANSPARENT` undrawn |
| `Bitmap8` | `put_transparent_at(sprite, x, y)` | Draws a sprite at x, y, clipped, leaving `TRANSPARENT` undrawn |
| `StuntsShape` | `verts` | The vertices |
| `StuntsShape` | `prims` | The primitives. Each has `type`, `flags`, `materials`, and `indices` (into `verts`). |
| `Dashboard` | `update(steering, speed, rpm, knob, changing_gear, gear_timer) -> bool` | The method that a `views.set_dashboard_base` subclass overrides ([views.md](views.md)) |
| `Dashboard` | `car` | The `CarData` that it reads |
| `Hud` | `finish_at_once` | True stops the timer at the car's own finish, not at the race's end. A `hud` view entry sets it. |
