Covers: game/modding/api/files_api.gd, game/modding/api/game_files_api.gd (add_file, add_chunk, read_bytes, load_res), game/modding/api/api_group.gd (name_problem), game/modding/stunts_plugin.gd (provide, service, has_plugin, log_*, fail), game/sim/game_files.gd, game/modding/plugin_host.gd (services, data folders), game/sim/bto_vm.gd (polar_angle), game/sim/coplanar.gd, game/sim/material_colors.gd, game/sim/shape_mesh.gd, game/sim/shape.gd (is_polygon, PRIM_FLAG_*, prims, verts), game/sim/stunts_sprite.gd (parse, TRANSPARENT, members), game/sim/res_file.gd (chunks), game/menu/bitmap8.gd (put_shape_transparent, put_transparent_at), game/sim/track.gd (SIZE), game/sim/track_map.gd (SIZE, TILE, ROAD, ICE), game/sim/track_guide.gd (NONE), game/sim/track_mesh.gd (the depth and width constants, triangulate, material_of), game/view/track_scenery.gd (ANIMATED_PAINT), game/sim/game_font.gd (format_time, pad_int), game/sim/car_sim.gd (INPUT_*, Z_OFFSET), game/track_view.gd (TILE), game/modding/view_registry.gd (layer_bit, LAYER_*, MENU_VIEW, original_rect), game/modding/car_paint.gd (FIRST_NEW), game/input/controllers.gd (RUMBLE_KINDS), game/menu/controls_menu.gd (rumble_sample, edit, fit), game/menu/eval_screen.gd (outcome_of, time_texts, stat_texts), game/modding/binding_source.gd, game/sim/dashboard.gd (update, car), game/view/hud.gd (finish_at_once), game/next_frame.gd

# Data files and services

## File names

No call takes or returns a file path. A file name is relative to the plugin's folder, its data
folder, or the game's files. The game refuses a name that is empty, starts with a slash or a scheme
such as `res://`, holds a backslash, or has a `.` or `..` part. A folder may be `""`, the top.

## A plugin's own files

Godot does not import a plugin's files, because they are a plain folder or an archive's raw files.
So `load()` cannot read them. The `files` group reads them by name. Each call takes `where`: the
plugin's own folder, `FilesApi.OWN` (the default), or its data folder, `FilesApi.DATA`.

| Call | Returns |
|---|---|
| `has(name, where)` | True when the file exists |
| `list(folder := "", where)` | The file names in the folder, less names the game would refuse |
| `read_bytes(name, where)` | A `PackedByteArray`, empty when it cannot be read |
| `read_text(name, where)` | UTF-8 text, `""` when it cannot be read |
| `load_image(name, where)` | An `Image` from `.png`, `.jpg`, `.jpeg`, `.webp`, `.bmp`, `.tga`, `.svg` or `.ktx` |
| `load_sprite(name, where, x := 0, y := 0)` | A `StuntsSprite` placed at x, y: the image in the game's palette, for the menus' pictures and the editor's icons. Each pixel takes the nearest color, and a pixel below half alpha is transparent. |
| `load_sound(name, where, loop := false)` | An `AudioStream` from `.wav`, `.ogg` Vorbis or `.mp3`. With `loop`, it loops from its start. |
| `load_scene(name, where)` | A new node tree from glTF: `.gltf` with its files beside it, or `.glb`. Give it to `views.add_node`. |
| `load_script(name)` | One of the plugin's own scripts, a `GDScript`, for code picked at run time |

A load call returns null, and a read call its empty value, for a bad name or a file that cannot be
read. Each logs one warning with the plugin's id. `has` and `list` answer a missing file or folder
with no warning.

For JSON, call `JSON.parse_string(files.read_text(name))`. For a texture, call
`ImageTexture.create_from_image(files.load_image(name))`.

A plugin can check its files only when it runs. So check what the plugin needs in `_plugin_loaded`,
and call `fail(why)` when something is missing ([lifecycle.md](lifecycle.md)).
`docs/plugin_examples/files/` reads its tips from its own folder and keeps its place in the data
folder.

## The plugin's data folder

The data folder, `user://plugin_data/<id>/`, holds what the plugin saves. The game makes it on the
first write and keeps it when the plugin is switched off. In a scripted launch, the folder is
temporary and the game removes it at quit.

| Call | Does |
|---|---|
| `make_folder(folder)` | Makes a folder in the data folder; true when it exists already |
| `write_bytes(name, bytes)` | Writes the bytes to a file in the data folder |
| `write_text(name, text)` | Writes the text as UTF-8 |

Each returns false for a bad name or a failure. Read the files back with the calls above and
`FilesApi.DATA`:

```gdscript
# docs/plugin_examples/files/main.gd, shortened
var next := 0
if files.has("next.txt", FilesApi.DATA):
	next = files.read_text("next.txt", FilesApi.DATA).to_int()
files.write_text("next.txt", str(next + 1))
```

Save whenever something changes, or in `_plugin_unloading`. For small values, use `settings`
instead ([options.md](options.md)).

## Game file layers

Every read of a file of the original's game folder goes through the game file layers. These files
include shapes, pictures, texts, fonts, songs, cars and drivers. The levels stack, top first:

1. The plugins' "above" layers, the last added first.
2. The game folder itself.
3. The `cars/` folders.
4. The plugins' "below" layers, in load order.

A plugin's layer is a folder, or files that the plugin gives from code:

- The `data` folders of `plugin.cfg` go above, and its `data_below` folders go below. The game adds
  both just before `_plugin_loaded`.
- `game_files.add_file(name, bytes)` gives a whole file from code, above.
- `game_files.add_chunk(name, chunk, bytes)` gives one chunk of a resource file from code, above.
  `chunk` is four characters, such as `"edes"`.

The game files are one flat set, so a game file name here also refuses a `/`.

In a layer folder, a file replaces the game folder's file of that name, in any case: for example
`CARNEWC.RES` or `sdmsel.pvs`. A subfolder named after a resource file, such as `MAIN.RES/` or
`SDMSEL.PVS/`, holds single chunks of that file. Each chunk file is named by its chunk id, with any
extension after it. For example, `data/MAIN.RES/ewai.txt` is chunk `ewai` of `MAIN.RES`. A chunk
file holds the bytes that the unpacked file holds: a 2D shape's 16-byte header and pixels, or a text
without its 0.

The game builds a resource file in three steps:

1. It takes the whole file from the highest level that has one.
2. It replaces chunks with those of the levels above that level.
3. It adds the chunks of the levels below that the file lacks.

Fonts and songs are whole files only. Tracks, replays and high scores do not go through the layers,
and nothing is ever written to the game folder.

A layer below gives only what the game folder lacks. Use it for files that a player's game might
not have.

These calls read what the levels give now:

- `game_files.read_bytes(name)`: the file's bytes, empty when no level has the file. To patch a game
  file, read it, change the bytes and give them back with `add_file`:

  ```gdscript
  # game/plugins/quiet_intro/main.gd, shortened
  var song := game_files.read_bytes(SONG)
  # ... find the event at `at` ...
  song[at + 2] = 0
  game_files.add_file(SONG, song)
  ```

- `game_files.load_res(name)`: a resource file with its chunks, or null when no level has it or it
  does not parse.

The plugin's layers stay while it is on. They go when it is switched off or fails, with any cars
they gave ([cars.md](cars.md)).

A layer that changes race data of the game folder or a `cars/` folder makes its plugin a race plugin
([simulation.md](simulation.md)). Race data is a car's `simd`, `wall` or `plan` of `GAME.PRE`, or a
driver's files. A new car or a new driver does not make a race plugin.

## Services between plugins

A plugin can publish an object for other plugins by id:

```gdscript
provide("sample.greeter", self)            # the first plugin to provide an id keeps it
var greeter := service("sample.greeter")   # null when no plugin provides it
```

`provide` returns false, with a warning, when the id is taken. A service goes when its plugin is
switched off or fails. So look a service up each time you need it, and do not keep it. A plugin
that cannot work without another plugin's service lists that plugin in `depends`.

`has_plugin(plugin_id, version := "")` is true when that plugin is loaded and has not failed, at
that version if one is given.

## Logging

`log_info(text)`, `log_warning(text)` and `log_error(text)` print the text with `"[<id>] "` before
it. Warnings and errors go through Godot's `push_warning` and `push_error`. The game's own messages
about a plugin use the same tag, and so does the one warning that a refused call logs:
`[<id>] <group>.<call>: <reason>`. The log calls keep working after the plugin is switched off.

## Core helpers plugins may call

These core classes are public for plugins. The game keeps their names and signatures.

| Class | What a plugin may use |
|---|---|
| `BtoVm` | `polar_angle(z, y)`: the original's angle of a vector, -512 to 512 on a 1024-unit circle; `& 0x3FF` gives 0 to 1023 |
| `Coplanar` | `analyze(shape)` and `poly_normal(poly)`: a shape's coplanar layers and a polygon's normal |
| `MaterialColors` | `PATTERN`, `PATTERN_MASK` and `PALETTE_INDEX`: a material's dither flag, its 4x4 pixel mask (0 is invisible) and its palette color |
| `StuntsShape` | `is_polygon(type)`: true for the primitive types 3 to 10, the polygons. `PRIM_FLAG_TWOSIDED` and `PRIM_FLAG_ZBIAS`: the bits of a primitive's `flags`. |
| `StuntsSprite` | `parse(bytes)`: a sprite from a 2D shape's bytes, such as a `ResFile` chunk. `TRANSPARENT`: the palette index that a sprite leaves undrawn. |
| `TrackMesh` | `LAYER_DEPTH_PUSH` and `LAYER_DEPTH_BIAS`: the depth values that a shader matches to the drawn track. `triangulate(poly)`: the triangle indices of a polygon's corners, cut as the original fills the outline. `material_of(prim, paint)`: the material that a paint job gives a polygon, as the track draws it. |
| `ShapeMesh` | `SCALE`: the original's units to Godot's, 0.01 (z is negated). `LAYER_DEPTH_PUSH`, `LAYER_DEPTH_BIAS` and `H_STRETCH`: the depth and width values, different from `TrackMesh`'s, that a shader matches to the drawn shapes. `horizontal_stretch(camera)`: `H_STRETCH` for a camera, for the code that places a point on the screen. `plugin_colors`: the colors that plugins gave to materials past the original's list. `is_see_through(material)`: true for a dithered material with an empty mask, which is never drawn. |
| `Track`, `TrackMap`, `TrackView` | `Track.SIZE` and `TrackMap.SIZE`: the tiles along one side of the track, 30. `TrackMap.TILE`: the world units of one tile, 1024. `TrackMap.ROAD` and `ICE`: two of the original's surface types. `TrackView.TILE`: the scene units of one tile, 10.24. |
| `TrackScenery` | `ANIMATED_PAINT`: the paint job of animated track elements for each game frame, modulo 16 |
| `TrackGuide` | `NONE`: the piece number for no piece, -1 |
| `CarSim` | `INPUT_ACCELERATE`, `INPUT_BRAKE`, `INPUT_STEER_RIGHT`, `INPUT_STEER_LEFT`, `INPUT_SHIFT_UP` and `INPUT_SHIFT_DOWN`: the bits of the original's input byte. `Z_OFFSET`: what to add to a car's `position.z` for the original's Z. The steering step is in [simulation.md](simulation.md#the-steering-step). |
| `ViewRegistry` | `layer_bit(layer)`: a render layer (1 to 20) as a cull mask or `layers` bit. `LAYER_CAR`: car 0's render layer, with car 1 on the next. `LAYER_MOVING`: crash pieces and the start truck. `LAYER_DEPTH`: a camera that sees it, but not layer 1, makes the drawings write the shading's depth color. `MENU_VIEW`: the `seat` of a car menu's frame; a race's views are 0 and 1. `original_rect(size)`: where the original's 320x200 picture lies in a view of that size. |
| `CarPaint` | `FIRST_NEW`: the first material past the original's 129, where `game_files.add_colors` starts |
| `Controllers` | `RUMBLE_KINDS`: the game's own rumble kinds and their names ([input.md](input.md#rumble)) |
| `ControlsMenu` | `rumble_sample(kind)` and `DEFAULT_SAMPLE`: `[weak, strong, seconds]` that a Controls page plays for a rumble kind. `edit(source)`: shows a `BindingSource`'s pages. `fit(label)`: a label without the dialog's layout characters, cut to fit. |
| `BindingSource` | The base of a plugin's own Controls pages ([input.md](input.md#a-controls-page-of-your-own)) |
| `EvalScreen` | `outcome_of(total, field_144)`, `time_texts(t, fps, finish, penalty, suffix)` and `stat_texts(t, end_frame, stats)`: the results screen's outcome and lines ([menus.md](menus.md#the-evaluation-screen)) |
| `GameFont` | `format_time(frames, fps, fraction)` and `pad_int(value, width, zeros)`: the game's own text for times and numbers |
| `NextFrame` | `await NextFrame.of(get_tree())`: waits one frame. Use it for every frame wait. After the window closes, it never returns, so the plugin's loop stops. |

## Members of passed types

Some calls give or take core objects. A plugin uses only these members of them:

| Type | Members |
|---|---|
| `StuntsSprite` | `width`, `height`, `pixels` (palette indexes) and `hires` (a sharper `Image`, a whole multiple of the size, or null) |
| `ResFile` | `chunks`: the chunks by id, each a `PackedByteArray` |
| `Bitmap8` | `put_shape_transparent(sprite)` and `put_transparent_at(sprite, x, y)`: a sprite drawn at its own place, or at x, y and clipped, leaving `TRANSPARENT` undrawn |
| `StuntsShape` | `verts` and `prims`. Each primitive has `type`, `flags`, `materials` and `indices` (into `verts`). |
| `Dashboard` | `update(steering, speed, rpm, knob, changing_gear, gear_timer) -> bool`, which a `views.set_dashboard_base` subclass overrides, and `car`, the `CarData` it reads ([views.md](views.md)) |
| `Hud` | `finish_at_once`: true stops the timer at the car's own finish, not at the race's end. A `hud` view entry sets it. |
