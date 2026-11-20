Covers: game/modding/stunts_plugin.gd (loaders, add_data, add_file, add_chunk, game_file, game_res, load_sprite, data_dir, provide, service, log_*, fail), game/sim/game_files.gd, game/modding/plugin_host.gd (services, data folders)

# Data files and services

## A plugin's own files

Godot does not import a plugin's files (they are a plain folder, or an archive's raw files), so
`load()` cannot read them. Use the loaders on `StuntsPlugin`. Each takes a path relative to the folder
of `plugin.cfg` (or a `res://`, `user://` or absolute path) and returns null (`""` for text), with a
warning tagged with the plugin's id, when the file cannot be read.

| Call | Gives |
|---|---|
| `path(relative)` | The file's full path (`info.dir` joined with it) |
| `read_bytes(file)` | A PackedByteArray, or null |
| `read_text(file)` | UTF-8 text, or "" |
| `read_json(file)` | The parsed JSON value, or null (the parse error is logged) |
| `load_image(file)` | An Image (`.png`, `.jpg`, `.jpeg`, `.webp`, `.bmp`, `.tga`, `.svg`, `.ktx`) |
| `load_texture(file)` | An ImageTexture of it |
| `load_sound(file, loop := false)` | An AudioStream (`.wav`, `.ogg` Vorbis, `.mp3`), looping from its start when `loop` |
| `load_scene(file)` | A new node tree from glTF (`.gltf` with its files beside it, or `.glb`); the caller owns it |
| `load_sprite(file, x := 0, y := 0)` | A `StuntsSprite`: the image in the game's palette (each pixel the nearest colour, transparent below half alpha), for the menus' pictures and editor icons |
| `image_from_buffer(bytes, ext)`, `sound_from_buffer(bytes, ext, loop)` | Static: decode bytes by extension |

A plugin can only check its files when it runs, so check what it needs in `_plugin_loaded` and
`fail(why)` when something is missing ([lifecycle.md](lifecycle.md#failing)).

## Game file layers

Every read of a file of the original's game folder (shapes, pictures, texts, fonts, songs, cars,
drivers) goes through `GameFiles`, which stacks levels, top first:

1. The plugins' "above" layers, the last loaded first.
2. The game folder itself.
3. The `cars/` folders.
4. The plugins' "below" layers, in load order.

A plugin's layer is a folder, or files given from code:

- `plugin.cfg`'s `data` folders go above, its `data_below` folders below. Both are added right before
  `_plugin_loaded`.
- `add_data(relative := "data", below := false)` adds another folder. It returns how many files and
  chunks it gives.
- `add_file(file, bytes)` gives a whole file from code (above).
- `add_chunk(file, chunk, bytes)` gives one chunk of a resource file from code (above).

In a layer folder, a file stands for the game folder's file of that name, in any case (`CARNEWC.RES`,
`sdmsel.pvs`). A folder named after a resource file (`MAIN.RES/`, `SDMSEL.PVS/`) holds single chunks of
it, each file named by its chunk id with any extension after it: `data/MAIN.RES/ewai.txt` is chunk
`ewai` of MAIN.RES (the text `wai`), in the bytes the unpacked file holds (a 2D shape's 16-byte header and pixels, a
text without its 0). A resource file is the whole file of the highest level that has one, with its
chunks replaced by those of the levels above and given those of the levels below that it lacks. Fonts
and songs are whole files only. Tracks, replays and high scores are never looked up, and nothing is
ever written to the game folder.

A layer below gives only what the game folder lacks: use it for files a user's game might not have.

Reading what the levels give now:

- `game_file(file) -> PackedByteArray`: the file's bytes (empty when no level has it). The original's
  is read under the plugins' layers, so a plugin can patch a game file:

  ```gdscript
  # game/plugins/quiet_intro/main.gd, shortened
  var song := game_file(SONG)
  # ... find the event at `at` ...
  song[at + 2] = 0
  add_file(SONG, song)
  ```

- `game_res(file) -> ResFile`: a resource file with its chunks, null when no level has it.

A plugin's layers stay while it is on, and go when it is switched off (with any cars they gave). A
plugin that fails keeps them. A layer that changes race data the game folder has (a car's `simd`,
GAME.PRE's `wall` or `plan`, a driver's files) makes its plugin a sim plugin
([simulation.md](simulation.md#sim-plugins)); a new car or driver does not.

## The plugin's data folder

`data_dir()` is the plugin's own writable folder, `user://plugin_data/<id>/`, made when first asked
for (a temporary folder in a scripted launch, removed at quit); "" when there is none. Save there in
`game_quit` or whenever something changes. For small values, `set_option` is simpler
([options.md](options.md)).

## Services between plugins

A plugin can publish an object for others by id:

```gdscript
provide("sample.greeter", self)            # the first to provide an id keeps it
var greeter := service("sample.greeter")   # null when no plugin provides it
```

`provide` returns false, with a warning, when the id is taken. Services go when their plugin is
switched off or fails, so look a service up when you need it rather than keeping it. A plugin that
cannot work without another's service should list that plugin in `depends`. The game itself provides
`"controller.rumble"` (the game controllers, when there are any; [input.md](input.md#game-controllers)).

Other plugins are also visible as `host.loaded` (their `PluginInfo`s, each with its `plugin` object),
`host.running(id, version := "")` and `host.info_of(id)`.

## Logging

`log_info(text)`, `log_warning(text)` and `log_error(text)` print with `"[<id>] "` before the text
(`tag(text)` gives that string). Warnings and errors go through Godot's `push_warning` and
`push_error`. The game's own messages about a plugin use the same tag.
