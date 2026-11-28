Covers: game/modding/plugin_host.gd (discovery, outside plugins, API_VERSION), game/modding/plugin_info.gd (agreed), game/menu/plugins_page.gd (agree_outside), game/main.gd (plugin launch flags), game/modding/stunts_plugin.gd (overview), docs/plugin_examples/

# Writing plugins for Stunts Improved

A plugin is a folder with a `plugin.cfg` manifest and a GDScript entry script that extends
`StuntsPlugin`. Each time the player switches the plugin on, the game makes one object of its entry
script, the entry object. The entry object is the plugin's whole view of the game. Its seven groups
are `files`, `settings`, `game_files`, `views`, `sound`, `input` and `race`. The plugin also joins
named hooks, which the game runs at fixed points. The `_menus_ready` hook passes a menus object, and
the race hooks pass a `sim` object.

No call takes the plugin's id, and no call takes or returns a file path. The entry object records
everything the plugin makes through it. So the Plugins page on the Options menu can switch the
plugin off while the game runs, and nothing of it is left but its data folder and saved settings.

With no plugin on, the game is the original. No hook runs, the race has no plugin code, and replays
and high scores are the original's.

## Page map

Start here:

- [getting-started.md](getting-started.md): a tutorial that builds a small plugin step by step.
- [plugin-cfg.md](plugin-cfg.md): every key of `plugin.cfg`.
- [lifecycle.md](lifecycle.md): load order, `_plugin_loaded`, hooks, live switching and failing.
- [options.md](options.md): the `settings` group, the settings screen, and race options recorded in
  `.RPX` and `.TRX` sidecars.

Topics:

- [menus.md](menus.md): the menus object: menu entries, screens, the main menu, messages and the
  race setup.
- [views.md](views.md): the `views` group: the race's picture, models, cameras, post-process passes,
  overlays, race containers and seat views.
- [simulation.md](simulation.md): the `race` group and the `sim` object: routines, entities, plugin
  race state, events, the opponent driver and determinism.
- [input.md](input.md): the `input` group: actions, tick values, routing, binding pages and game
  controllers.
- [sound.md](sound.md): the `sound` group: sound cards, sound events, streams and notes, and the menu
  song.
- [cars.md](cars.md): cars in the `game_files` group: the car list, copying and recolouring cars,
  and new colours.
- [track-pieces.md](track-pieces.md): track pieces on original stand-ins and the `.TRX` sidecar.
- [data-and-services.md](data-and-services.md): the `files` and `game_files` groups, the data
  folder, services between plugins, logging, and the core helpers a plugin may call.

Generated reference, which `game/tools/plugin_docs.gd` writes from the code's own tables:

- [stunts-plugin.md](stunts-plugin.md): every call of the entry object and of each group and object
  it passes, with the comment from the source.
- [hooks.md](hooks.md): every hook with its kind, arguments and plugin method, and the sim events.
- [features.md](features.md): the feature names that `requires` and `has_feature` take.
- [sim-routines.md](sim-routines.md): the routines a race plugin can wrap, with what each reads and
  writes.
- [view-entries.md](view-entries.md): the entries of the race's picture.
- [input-actions.md](input-actions.md): the core's actions and the controller button names.

## Examples

Each example is one small plugin for one group, outside every search folder. Copy one to a plugin
folder, or launch with `--plugins-dir=docs/plugin_examples` to load them all.

| Example | Group | What the player sees |
|---|---|---|
| [files/](../plugin_examples/files/) | `files` | A driving tip from `tips.txt` at each race's start; the data folder keeps which comes next |
| [settings/](../plugin_examples/settings/) | `settings` | A race count over each race, with options from `plugin.cfg` and from code |
| [game_files/](../plugin_examples/game_files/) | `game_files` | A gold Countach in the car menus, copied and recoloured from the player's files |
| [views/](../plugin_examples/views/) | `views` | A helicopter camera on the camera key, and a pass that darkens the picture's corners |
| [sound/](../plugin_examples/sound/) | `sound` | A falling bell on each crash, from a sound listener |
| [input/](../plugin_examples/input/) | `input` | A horn on a key the Controls pages can rebind, with controller rumble |
| [race/](../plugin_examples/race/) | `race` | Nitro on a key, through a routine wrap, plugin race state and a race option |
| [menus/](../plugin_examples/menus/) | menus object | An Extras entry that asks a question and shows a message |

The plugins shipped with the game are in `game/plugins/` and use the same API:

| Plugin | Uses |
|---|---|
| `split_screen` | The opponent driver, a race container, seat views, binding pages, car rumble |
| `boost` | Routine wraps, overlays, a post-process pass, a dashboard base, rumble |
| `analog_controls` | Tick values, controller sticks and triggers, per-car engine and brake scales, the `race_input` filter |
| `wide_dash` | Overlays, the dashboard place, Display Options entries |
| `minimap` | Overlays per seat view, the track's path, options |
| `quiet_intro` | A game file layer made from code, with the menu song played again |
| `jukebox` | Streams for the menu songs, music, cosmetic actions, the data folder |
| `path_indicator` | The track's path and progress, a tile's drawings, plugin nodes in the race's scene |
| `chase_cam` | Cameras in place of original modes, left out of replays and with their own dashboard switches |
| `respawner` | Race hooks, plugin actions in the race, respawning, the path and progress |
| `shadows` | A shading stage, depth cameras on render layers, shader globals, both seat views |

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

Only the game's own plugins and those in the folder that `--plugins-dir` names follow their
`default_on`. Every other plugin starts switched off. The first time the player switches on such a
plugin, the Plugins page warns that a plugin from outside the game can do anything the game can. It
lists each plugin's layers and requires, and whether it changes races. The warning never shows again
once the player agrees.

The first plugin found with an id keeps it. A later plugin with the same id is listed with a problem
and never loads. When the player opens the Plugins page, the game finds plugins put into the search
folders since launch and loads those that are on.

## API version and features

The `api` key of `plugin.cfg` names the plugin API the plugin was written for. The game runs
plugins from `PluginHost.API_OLDEST` to `PluginHost.API_VERSION`, which are both 1.

Smaller capabilities are named features ([features.md](features.md)), which change without a new
API version. List the features a plugin needs in `requires`. The game skips a plugin that needs a
feature it lacks, and the Plugins page shows the reason. At run time, a plugin can check one with
`has_feature("name")`.
