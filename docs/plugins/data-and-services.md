Covers: game/modding/stunts_plugin.gd (loaders, add_data, add_file, add_chunk, game_file, game_res, load_sprite, data_dir, provide, service, log_*, fail), game/sim/game_files.gd, game/modding/plugin_host.gd (services, data folders), game/sim/bto_vm.gd (polar_angle), game/sim/coplanar.gd, game/sim/material_colors.gd, game/sim/shape_mesh.gd, game/sim/shape.gd (is_polygon, PRIM_FLAG_*), game/sim/stunts_sprite.gd (TRANSPARENT), game/sim/track.gd (SIZE), game/sim/track_map.gd (SIZE, TILE), game/sim/track_guide.gd (NONE), game/sim/track_mesh.gd (the depth and width constants, triangulate, material_of), game/sim/game_font.gd (format_time, pad_int), game/sim/car_sim.gd (INPUT_*, Z_OFFSET), game/track_view.gd (TILE), game/modding/view_registry.gd (layer_bit), game/modding/plugin_host.gd (files_at), game/game_settings.gd (forget), game/input/controllers.gd (car_rumble and its constants), game/menu/controls_menu.gd (rumble_sample), game/menu/eval_screen.gd (outcome_of, time_texts, stat_texts), game/input/player_bindings.gd, game/next_frame.gd

# Data files and services

## A plugin's own files

Godot does not import a plugin's files, because they are a plain folder or an archive's raw files.
So `load()` cannot read them. Use the loaders of `StuntsPlugin` instead.

Each loader takes a path relative to the folder of `plugin.cfg`, or a `res://`, `user://` or
absolute path. When the file cannot be read, the loader logs a warning tagged with the plugin's id
and returns null, or `""` for text.

| Call | Returns |
|---|---|
| `path(relative)` | The file's full path: `info.dir` joined with `relative` |
| `read_bytes(file)` | A `PackedByteArray`, or null |
| `read_text(file)` | UTF-8 text, or `""` |
| `read_json(file)` | The parsed JSON value, or null. A parse error is logged. |
| `load_image(file)` | An `Image` from `.png`, `.jpg`, `.jpeg`, `.webp`, `.bmp`, `.tga`, `.svg` or `.ktx` |
| `load_texture(file)` | An `ImageTexture` of the image |
| `load_sound(file, loop := false)` | An `AudioStream` from `.wav`, `.ogg` Vorbis or `.mp3`. With `loop`, it loops from its start. |
| `load_scene(file)` | A new node tree from glTF: `.gltf` with its files beside it, or `.glb`. The caller owns the tree. |
| `load_sprite(file, x := 0, y := 0)` | A `StuntsSprite` placed at x, y: the image in the game's palette, for the menus' pictures and the editor's icons. Each pixel takes the nearest colour, and a pixel below half alpha is transparent. |
| `image_from_buffer(bytes, ext)`, `sound_from_buffer(bytes, ext, loop := false)` | Static: an image or a sound decoded from bytes by extension |

A plugin can check its files only when it runs. So check what the plugin needs in `_plugin_loaded`,
and call `fail(why)` when something is missing ([lifecycle.md](lifecycle.md)).

## Game file layers

Every read of a file of the original's game folder goes through `GameFiles`. These files include
shapes, pictures, texts, fonts, songs, cars and drivers. `GameFiles` stacks levels, top first:

1. The plugins' "above" layers, the last added first.
2. The game folder itself.
3. The `cars/` folders.
4. The plugins' "below" layers, in load order.

A plugin's layer is a folder, or files that the plugin gives from code:

- The `data` folders of `plugin.cfg` go above, and its `data_below` folders go below. The host adds
  both just before `_plugin_loaded`.
- `add_data(relative := "data", below := false)` adds another folder and returns how many files and
  chunks it gives.
- `add_file(file, bytes)` gives a whole file from code, above.
- `add_chunk(file, chunk, bytes)` gives one chunk of a resource file from code, above.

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

A layer below gives only what the game folder lacks. Use it for files that a user's game might not
have.

These calls read what the levels give now:

- `game_file(file) -> PackedByteArray`: the file's bytes, empty when no level has the file. To
  patch a game file, read it, change the bytes and give them back with `add_file`:

  ```gdscript
  # game/plugins/quiet_intro/main.gd, shortened
  var song := game_file(SONG)
  # ... find the event at `at` ...
  song[at + 2] = 0
  add_file(SONG, song)
  ```

- `game_res(file) -> ResFile`: a resource file with its chunks, or null when no level has it.

A plugin's layers stay while the plugin is on. They go when the plugin is switched off, with any
cars they gave. A plugin that fails keeps its layers.

A layer that changes race data of the game folder or a `cars/` folder makes its plugin a sim plugin
([simulation.md](simulation.md)). Race data is a car's `simd`, `wall` or `plan` of `GAME.PRE`, or a
driver's files. A new car or a new driver does not make a sim plugin.

## The plugin's data folder

`data_dir()` returns the plugin's own writable folder, `user://plugin_data/<id>/`. The host makes
the folder the first time the plugin asks for it. In a scripted launch, the folder is temporary and
the host removes it at quit. `data_dir()` returns `""` when there is no folder.

Save to the folder in `game_quit`, or whenever something changes. For small values, use
`set_option` instead ([options.md](options.md)).

## Services between plugins

A plugin can publish an object for other plugins by id:

```gdscript
provide("sample.greeter", self)            # the first plugin to provide an id keeps it
var greeter := service("sample.greeter")   # null when no plugin provides it
```

`provide` returns false, with a warning, when the id is taken. A service goes when its plugin is
switched off or fails. So look a service up each time you need it, and do not keep it. A plugin
that cannot work without another plugin's service lists that plugin in `depends`.

The game itself provides `"controller.rumble"`, its game controllers ([input.md](input.md)), in
every launch that is not scripted.

Other plugins are also visible through the host:

- `host.loaded`: their `PluginInfo`s, each with its `plugin` object.
- `host.running(id, version := "")`: true when the plugin is loaded and has not failed, at that
  version if one is given.
- `host.info_of(id)`: the plugin's `PluginInfo`, or null.

## Core helpers plugins may call

These core classes are public for plugins. The game keeps their names and signatures.

| Class | What a plugin may use |
|---|---|
| `BtoVm` | `polar_angle(z, y)`: the original's angle of a vector, -512 to 512 on a 1024-unit circle; `& 0x3FF` gives 0 to 1023 |
| `Coplanar` | `analyze(shape)` and `poly_normal(poly)`: a shape's coplanar layers and a polygon's normal |
| `MaterialColors` | `PATTERN`, `PATTERN_MASK` and `PALETTE_INDEX`: a material's dither flag, its 4x4 pixel mask (0 is invisible) and its palette colour |
| `StuntsShape` | `is_polygon(type)`: true for the primitive types 3 to 10, the polygons. `PRIM_FLAG_TWOSIDED` and `PRIM_FLAG_ZBIAS`: the bits of a primitive's `flags`. |
| `StuntsSprite` | `TRANSPARENT`: the palette index that a sprite leaves undrawn |
| `TrackMesh` | `LAYER_DEPTH_PUSH` and `LAYER_DEPTH_BIAS`: the depth values that a shader matches to the drawn track. `triangulate(poly)`: the triangle indices of a polygon's corners, cut as the original fills the outline. `material_of(prim, paint)`: the material that a paint job gives a polygon, as the track draws it. |
| `ShapeMesh` | `LAYER_DEPTH_PUSH`, `LAYER_DEPTH_BIAS` and `H_STRETCH`: the depth and width values, different from `TrackMesh`'s, that a shader matches to the drawn shapes. `horizontal_stretch(camera)`: `H_STRETCH` for a camera, for the code that places a point on the screen. `plugin_colors`: the colours that plugins gave to materials past the original's list. `is_see_through(material)`: true for a dithered material with an empty mask, which is never drawn. |
| `Track`, `TrackMap`, `TrackView` | `Track.SIZE` and `TrackMap.SIZE`: the tiles along one side of the track, 30. `TrackMap.TILE`: the world units of one tile, 1024. `TrackView.TILE`: the scene units of one tile, 10.24. |
| `TrackGuide` | `NONE`: the piece number for no piece, -1 |
| `CarSim` | `INPUT_ACCELERATE`, `INPUT_BRAKE`, `INPUT_STEER_RIGHT`, `INPUT_STEER_LEFT`, `INPUT_SHIFT_UP` and `INPUT_SHIFT_DOWN`: the bits of the original's input byte. `Z_OFFSET`: what to add to a car's `position.z` for the original's Z. The steering step is in [simulation.md](simulation.md#the-steering-step). |
| `ViewRegistry` | `layer_bit(layer)`: a render layer (1 to 20) as a cull mask or `layers` bit |
| `PluginHost` | `files_at(dir)`: the files in a folder, without the names that the engine lists but cannot open |
| `GameSettings` | `forget(section, key)`: removes and saves one entry that nothing reads any more |
| `Controllers` | `car_rumble(car, off, state)`, `new_car_rumble_state()`, `CAR_PULSE`, `END_RUMBLE`, `END_KINDS` and `RUMBLE_KINDS`: the game's rumble rules ([input.md](input.md#game-controllers)) |
| `ControlsMenu` | `rumble_sample(kind)` and `DEFAULT_SAMPLE`: `[weak, strong, seconds]` that a Controls page plays for a rumble kind |
| `EvalScreen` | `outcome_of(total, field_144)`, `time_texts(t, fps, finish, penalty, suffix)` and `stat_texts(t, end_frame, stats)`: the results screen's outcome and lines ([menus.md](menus.md#the-evaluation-screen)) |
| `GameFont` | `format_time(frames, fps, fraction)` and `pad_int(value, width, zeros)`: the game's own text for times and numbers |
| `PlayerBindings` | `new(router, controllers)`: the key and pad bindings of one player, for a Controls page |
| `NextFrame` | `await NextFrame.of(get_tree())`: waits one frame. Use it for every frame wait. After the window closes, it never returns, so the plugin's loop stops. |

## Logging

`log_info(text)`, `log_warning(text)` and `log_error(text)` print the text with `"[<id>] "` before
it. `tag(text)` returns that string. Warnings and errors go through Godot's `push_warning` and
`push_error`. The game's own messages about a plugin use the same tag.
