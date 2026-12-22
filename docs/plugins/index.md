Covers: game/modding/plugin_host.gd (discovery, outside plugins, API_VERSION), game/modding/plugin_info.gd (agreed), game/menu/plugins_page.gd (agree_outside), game/main.gd (plugin launch flags), game/modding/stunts_plugin.gd (overview), docs/plugin_examples/

# Writing plugins for Modern Stunts

A plugin is a folder with at least two files:

- `plugin.cfg`, the manifest.
- An entry script in GDScript that extends `StuntsPlugin`.

Each time the player switches the plugin on, the game makes one object of the entry script. This
guide calls that object the entry object. All the plugin's calls go through it.

The entry object has seven groups of calls: `files`, `settings`, `game_files`, `views`, `sound`,
`input`, and `race`. The plugin also joins hooks. The game runs each hook at a fixed point. The
`menus_ready` hook passes a menus object, and the race hooks pass a `sim` object.

No call takes the plugin's own id. No call takes or returns a file path. Calls take file names
instead. The entry object records everything that the plugin makes through it. So the player can
switch the plugin off while the game runs, and only its data folder and its saved settings stay.

With no plugin on, the game is the original. No hook runs, and races run no plugin code. Replays and
`.HIG` high score files are the original's.

## Pages in this guide

Start with these pages:

| Page | What it covers |
|---|---|
| [getting-started.md](getting-started.md) | A tutorial that builds a small plugin step by step |
| [plugin-cfg.md](plugin-cfg.md) | Every key of `plugin.cfg`, load order, and why a plugin does not load |
| [lifecycle.md](lifecycle.md) | When plugin code runs, hooks, switching on and off, failing, and unavailable plugins |
| [options.md](options.md) | The `settings` group, the settings screen, and race options in `.RPX` and `.TRX` files |

Topic pages:

| Page | What it covers |
|---|---|
| [menus.md](menus.md) | The menus object: menu entries, screens, the main menu, messages, and the race setup |
| [views.md](views.md) | The `views` group: the race's picture, models, cameras, post-process passes, overlays, race containers, and seat views |
| [simulation.md](simulation.md) | The `race` group and the `sim` object: routines, entities, race state, events, the opponent driver, and determinism |
| [input.md](input.md) | The `input` group: actions, tick values, routing, binding pages, and game controllers |
| [sound.md](sound.md) | The `sound` group: sound cards, sound events, streams, notes, and the menu song |
| [cars.md](cars.md) | Cars in the `game_files` group: the car list, copied and recoloured cars, and new colours |
| [track-pieces.md](track-pieces.md) | Track pieces on original stand-ins, and the `.TRX` file |
| [data-and-services.md](data-and-services.md) | The `files` and `game_files` groups, the data folder, services between plugins, logging, and the core helpers a plugin may call |

`game/tools/plugin_docs.gd` generates these pages from the code's own tables:

| Page | What it lists |
|---|---|
| [stunts-plugin.md](stunts-plugin.md) | Every call of the entry object, of each group, and of each API object it passes, with its comment from the source |
| [hooks.md](hooks.md) | The sim events, and every hook with its kind, its arguments, and its method name |
| [features.md](features.md) | The feature names that `requires` and `has_feature` take |
| [sim-routines.md](sim-routines.md) | The routines a race plugin can wrap, with what each reads and writes |
| [view-entries.md](view-entries.md) | The entries of the race's picture |
| [input-actions.md](input-actions.md) | The core's actions and the controller button names |

## Examples

Each example is one small plugin for one group. The `race` group has none: read the shipped `boost`
plugin in `game/plugins/boost/`. The examples are in no search folder. To try one,
copy it to a search folder. To load them all, launch with `--plugins-dir=docs/plugin_examples`.

| Example | Group | What the player sees |
|---|---|---|
| [files/](../plugin_examples/files/) | `files` | A driving tip from `tips.txt` at the start of each race. The data folder keeps which tip comes next. |
| [settings/](../plugin_examples/settings/) | `settings` | A race count over each race, with one option from `plugin.cfg` and one from code |
| [game_files/](../plugin_examples/game_files/) | `game_files` | A gold Countach in the car menus, copied and recoloured from the player's files |
| [views/](../plugin_examples/views/) | `views` | A helicopter camera on the camera key, and a pass that darkens the picture's corners |
| [sound/](../plugin_examples/sound/) | `sound` | A falling bell on each crash, from a sound listener |
| [input/](../plugin_examples/input/) | `input` | A horn on a key that the Controls pages can change, with controller rumble |
| [menus/](../plugin_examples/menus/) | menus object | An Extras entry that asks a question and shows a message |

## Shipped plugins

The plugins in `game/plugins/` ship with the game and use the same API:

| Plugin | What it uses |
|---|---|
| `split_screen` | The opponent driver, a race container, seat views, binding pages, and car rumble |
| `boost` | Routine wraps, race state, race options, plugin actions in the race, overlays, 3D nodes, a dashboard base, and rumble |
| `analog_controls` | Tick values, controller sticks and triggers, engine and brake scales per car, and the `race_input` filter |
| `wide_dash` | Overlays, the dashboard place, Display Options entries, and a `device_check` that hides it when every screen is 4:3 or narrower |
| `minimap` | Overlays on each seat view, the track's path, and options |
| `quiet_intro` | A game file layer made from code, with the menu song played again |
| `jukebox` | Streams for the menu songs, music, cosmetic actions, and the data folder |
| `path_indicator` | The track's path and progress, a tile's drawings, and plugin nodes in the race's scene |
| `chase_cam` | Cameras in place of original modes. They stay out of replays, and each has its own dashboard switch. |
| `respawner` | Race hooks, plugin actions in the race, respawning, and the path and progress |
| `reverse` | A wrap of the `update_car_speed` routine, `sim.set_backwards`, and `sim.shift_gear` |
| `rewinder` | `race.rewind_by` and `race.drive_on`, and a cosmetic action read only in races |
| `shadows` | A shading stage, depth cameras on render layers, shader globals, both seat views, and a `device_check` that hides it when the GPU rounds float textures |
| `baked_shadows` | A shading stage, shader globals, track decals that it shows and hides, and options |
| `textures` | A track surface with ground and sky, track decals for the road lines, and options |

## Where plugins live

### Search folders

The game searches these folders in this order:

| Order | Folder | Notes |
|---|---|---|
| 1 | `res://plugins/` | Inside the game's own pack. These are the game's own plugins. The player can switch them off but cannot remove them. |
| 2 | `plugins/` beside the game | The folder beside the executable, the `.AppImage` file, or the `.app`. When that folder is missing, a debug build uses the project root's `plugins/`. |

In each folder, every sub-folder with a `plugin.cfg` file is a plugin.

### Launches

| Launch | Plugins found |
|---|---|
| Normal | Folders 1 and 2 |
| With `--plugins-dir=PATH` | Folder 1 and `PATH`. `PATH` takes the place of folder 2. |
| Scripted, without `--plugins-dir` | None, not even the game's own |
| Straight into a race | None |

[flags.md](../flags.md#scripted-launches) says which launches are scripted. The plugins of a
scripted launch keep their data folders in a temporary folder.

### Archives

A `.pck` or `.zip` file in a search folder is an archive of plugins. Each plugin in it is under
`plugins/<folder>/`. The game mounts the archive at `res://`, so each plugin's folder becomes
`res://plugins/<folder>/`.

Besides `plugins/`, an archive may hold only these files:

- A `README` or `LICENSE` file at its root, with no extension, `.txt`, or `.md`.
- A root `__MACOSX/` folder.
- `.DS_Store` files.

The game does not mount an archive in the cases below, and the Plugins page lists the archive with
the reason:

- One of its `plugins/<folder>/` names is taken already, by the game's own plugins or by an earlier
  archive. Case does not count.
- It has no `plugins/<folder>/plugin.cfg`.
- It holds any other file outside `plugins/<folder>/`.
- The game cannot read or mount it.

`PluginHost.archive_problem` and `PluginHost.archive_files` hold the other rules for paths and for
the archive's format.

The game mounts an archive whether its plugins are on or off. Godot cannot unmount an archive, so it
stays mounted until the game quits.

### Plugins from outside the game

Two kinds of plugin follow their `default_on` key:

- The game's own plugins.
- Plugins in the folder that `--plugins-dir` names.

Every other plugin starts switched off. When the player switches on the first such plugin, the Plugins page
warns that a plugin from outside the game can do anything the game can. The warning lists each
plugin's `layers`, its `requires`, and whether it changes races. Once the player agrees, the warning
never shows again.

### Plugin ids

The first plugin found with an id keeps it. A later plugin with the same id is listed with a problem
and never loads.

### Plugins added while the game runs

When the player opens the Plugins page, the game looks for new plugins in the search folders. It
loads the new plugins that are on.

## API version and features

The `api` key of `plugin.cfg` names the plugin API version that the plugin was written for. The game
runs plugins from `PluginHost.API_OLDEST` to `PluginHost.API_VERSION`. Both are 1.

Smaller capabilities have names, called features ([features.md](features.md)). Features change
without a new API version. List the features a plugin needs in `requires`. The game does not load a
plugin that needs a feature it lacks, and the Plugins page shows the reason. At run time, a plugin
can check a feature with `has_feature("name")`.
