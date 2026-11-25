Covers: game/modding/plugin_host.gd (discovery, API_VERSION, has_feature), game/main.gd (plugin launch flags), game/modding/stunts_plugin.gd (overview)

# Writing plugins for Stunts Improved

A plugin is a folder with a `plugin.cfg` manifest and a GDScript entry script that extends
`StuntsPlugin`. When the plugin is on, the game makes one object of its entry script at launch. The
plugin then adds to the game's tables, such as menus, views, sounds, input actions, track pieces and
simulation routines. It also joins named hooks, which the game runs at fixed points.

A plugin never edits the game's own scripts or the original's files. The game records everything a
plugin adds as that plugin's, so the Plugins page on the Options menu can switch the plugin off and
on while the game runs.

With no plugin on, the game is the original. No hook runs, the race has no plugin code, and replays
and high scores are the original's.

## Page map

Start here:

- [getting-started.md](getting-started.md): a tutorial that builds a small plugin step by step.
- [plugin-cfg.md](plugin-cfg.md): every key of `plugin.cfg`.
- [lifecycle.md](lifecycle.md): load order, `_plugin_loaded`, hooks, ownership, live switching and
  failing.
- [options.md](options.md): settings, the settings screen, and race options recorded in `.RPX` and
  `.TRX` sidecars.

Topics:

- [menus.md](menus.md): the menus' tables, dialog boxes, Options and Extras buttons, screens, the
  evaluation screen and the opponent menu's entry.
- [views.md](views.md): the race's picture, models, cameras, post-process passes, the HUD and
  overlays, race containers and seat views.
- [simulation.md](simulation.md): sim plugins, the tick, routines, entities, plugin race state,
  events, the opponent driver and determinism.
- [input.md](input.md): actions, per-tick plugin bits, tick values, routing, binding pages and game
  controllers.
- [sound.md](sound.md): sound cards, sound events, streams and notes, and the menu song.
- [cars.md](cars.md): the car list, copying and repainting cars, and new colours.
- [track-pieces.md](track-pieces.md): track pieces on original stand-ins and the `.TRX` sidecar.
- [data-and-services.md](data-and-services.md): asset loaders, game file layers, the plugin's data
  folder, services between plugins and logging.

Generated reference, which `game/tools/plugin_docs.gd` writes from the code's own tables:

- [stunts-plugin.md](stunts-plugin.md): every public call of `StuntsPlugin`.
- [hooks.md](hooks.md): every hook with its kind, arguments and plugin method, and the sim events.
- [features.md](features.md): the feature names that `requires` and `has_feature` take.
- [sim-routines.md](sim-routines.md): the routines a sim plugin can replace or wrap, with what each
  reads and writes.
- [view-entries.md](view-entries.md): the entries of the race's picture.
- [input-actions.md](input-actions.md): the core's actions and the controller button names.

## Examples

The worked examples are outside every search folder. Copy one to a plugin folder, or launch with
`--plugins-dir=docs/plugin_examples` to load them all.

| Example | Shows |
|---|---|
| [docs/plugin_sample/](../plugin_sample/) | The empty layout: manifest keys, `_plugin_loaded`, `_menus_ready`, notifications |
| [docs/plugin_examples/horn/](../plugin_examples/horn/) | A plugin action, `action_pressed`, the `race_input` filter, the rumble service |
| [docs/plugin_examples/menus_data/](../plugin_examples/menus_data/) | An Extras entry, `[options]`, a data folder that replaces one text chunk, a car copied from code |
| [docs/plugin_examples/sim/](../plugin_examples/sim/) | Every sim hook, a wrapped routine, entity and attachment kinds, plugin race state |
| [docs/plugin_examples/wet_road/](../plugin_examples/wet_road/) | Race options, per-car grip, road queries, entity owners, fading that only the view sees |
| [docs/plugin_examples/track_pieces/](../plugin_examples/track_pieces/) | Three track pieces with models, icons, and surface and penalty callables |
| [docs/plugin_examples/views_and_sound/](../plugin_examples/views_and_sound/) | Lighting, models, a car renderer, a camera, a post-process pass, an overlay, a sound card, sound events, the menu song |

The plugins shipped with the game are in `game/plugins/` and use the same API:

| Plugin | Uses |
|---|---|
| `split_screen` | The opponent driver, a race container, seat views, binding pages |
| `boost` | Sim routines, overlays, a post-process pass, the camera offset, a dashboard base, rumble |
| `analog_controls` | Tick values, controller sticks and triggers, per-car engine and brake scales, the `race_input` filter, `takes_over` |
| `wide_dash` | Overlays, Display Options entries |
| `minimap` | Overlays per seat view, the frame's path, options |
| `quiet_intro` | A game file patched from code, with the menu song played again |
| `jukebox` | Streams for the menu songs, music, cosmetic actions, the data folder |
| `path_indicator` | The frame's path and progress, a tile's drawings, plugin nodes in the race's scene |
| `chase_cam` | Cameras in place of original modes, left out of replays and with their own dashboard switches, and the frame's ground |
| `respawner` | Sim hooks, plugin actions in the race, respawning, the path and progress |
| `shadows` | A shading stage, depth cameras on render layers, global uniforms, both seat views |

## Where plugins live

The game searches these folders in this order:

1. `res://plugins/<folder>/`, inside the game's own pack. These are the game's own plugins. The
   player can switch them off but not remove them.
2. `plugins/` beside the executable.
3. `user://plugins/`, in Godot's user folder for the game. On Linux, that is
   `~/.local/share/Stunts Improved/plugins/`.

`--plugins-dir=PATH` searches that one folder in place of 2 and 3. The game still finds its own
plugins. A scripted launch loads no plugins, not even the game's own, unless `--plugins-dir` is
given. Such a launch uses `--input-script`, `--rpl`, `--rpl-play`, `--write-movie` or
`--fixed-fps`, or runs headless. Its plugins keep their data folders in a temporary folder. A launch
straight into a race loads no plugins ([docs/flags.md](../flags.md)).

In each searched folder, every sub-folder with a `plugin.cfg` is a plugin. A `.pck` or `.zip` file
there is an archive that holds plugins under `plugins/<folder>/`. The game mounts the archive at
`res://`, so each plugin's folder becomes `res://plugins/<folder>/`. The game does not mount an
archive, and lists it as broken, in these cases:

- One of its `plugins/<folder>/` names is already taken, by the game's own plugins or an earlier
  archive.
- The game cannot read or mount it.
- It has no `plugins/<folder>/plugin.cfg`.
- It holds an entry outside `plugins/<folder>/`, other than a `README` or `LICENSE` file at its root
  (no extension, `.txt` or `.md`), a root `__MACOSX/` folder with its contents, or a `.DS_Store`
  file.
- It has an odd path (backslash, empty, `.` or `..` part), a name that is both a folder and a file,
  or two folders that differ only in case.

The game mounts an archive whether its plugins are on or off. The archive stays mounted, because
Godot cannot unmount it.

The first plugin found with an id keeps it. A later plugin with the same id is listed with a problem
and never loads. When the player opens the Plugins page, the game finds plugins put into the search
folders since launch and loads those that are on (`PluginHost.discover_new`).

## API version and features

The `api` key of `plugin.cfg` names the plugin API the plugin was written for. The game runs
plugins from `PluginHost.API_OLDEST` to `PluginHost.API_VERSION`, which are both 1.

Smaller capabilities are named features ([features.md](features.md)), which change without a new
API version. List the features a plugin needs in `requires`. The game skips a plugin that needs a
feature it lacks, and the Plugins page shows the reason. At run time, a plugin can check with
`host.has_feature("name")` and `host.has_hook("name")`.
