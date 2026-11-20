Covers: game/modding/plugin_host.gd (discovery), game/main.gd (plugin launch flags), game/modding/stunts_plugin.gd (overview)

# Writing plugins for Stunts Improved

A plugin is a folder with a `plugin.cfg` manifest and a GDScript entry script that extends
`StuntsPlugin`. The game finds it at start, makes one object of its entry script when it is on, and
lets it add to the game's tables (menus, views, sounds, input actions, track pieces, simulation
routines) and join named hooks the core runs at fixed points. A plugin never edits the game's own
scripts or the original's files. Everything it adds is recorded as its own, so the Options menu's
Plugins page can switch it off and on again while the game runs.

With no plugin on, the game is the original: no hook runs, the race has no plugin side at all, and
replays and high scores are exactly the original's.

## Page map

Start here:

- [getting-started.md](getting-started.md): a minimal plugin from scratch, step by step.
- [plugin-cfg.md](plugin-cfg.md): every key of `plugin.cfg`.
- [lifecycle.md](lifecycle.md): load order, `_plugin_loaded`, hooks, live switching, what gets cleaned up, failing.
- [options.md](options.md): settings, the settings screen, and race options recorded in `.RPX` and `.TRX` sidecars.

Topics:

- [menus.md](menus.md): the menus' tables, Options and Extras buttons, screens, the evaluation screen, the opponent menu's entry.
- [views.md](views.md): the race's picture, models, cameras, post-process passes, the HUD and overlays, race containers and seat views.
- [simulation.md](simulation.md): sim plugins, the tick, routines, entities, plugin race state, events, the opponent driver, determinism.
- [input.md](input.md): actions, per-tick plugin bits, tick values, routing, binding pages, game controllers.
- [sound.md](sound.md): sound cards, sound events, streams and notes, the menu song.
- [cars.md](cars.md): the car list, copying and repainting cars, new colours.
- [track-pieces.md](track-pieces.md): track pieces on original stand-ins and the `.TRX` sidecar.
- [data-and-services.md](data-and-services.md): asset loaders, game file layers, the plugin's data folder, services between plugins, logging.

Generated reference (written by `game/tools/plugin_docs.gd` from the code's own tables):

- [stunts-plugin.md](stunts-plugin.md): every public call of `StuntsPlugin`.
- [hooks.md](hooks.md): every hook with its kind, arguments and plugin method; the sim events.
- [features.md](features.md): the feature names `requires` and `has_feature` take.
- [sim-routines.md](sim-routines.md): the routines a sim plugin can replace or wrap, with what each reads and writes.
- [view-entries.md](view-entries.md): the entries of the race's picture.
- [input-actions.md](input-actions.md): the core's actions and the controller button names.

Worked examples, outside every search path (copy one to a plugin folder, or launch with
`--plugins-dir=docs/plugin_examples`):

| Example | Shows |
|---|---|
| [docs/plugin_sample/](../plugin_sample/) | The empty layout: manifest keys, `_plugin_loaded`, `_menus_ready`, notifications |
| [docs/plugin_examples/horn/](../plugin_examples/horn/) | A plugin action, `action_pressed`, the `race_input` filter, the rumble service |
| [docs/plugin_examples/menus_data/](../plugin_examples/menus_data/) | An Extras entry, `[options]`, a data folder replacing one text chunk, a car copied from code |
| [docs/plugin_examples/sim/](../plugin_examples/sim/) | Every sim hook, a wrapped routine, entity and attachment kinds, plugin race state |
| [docs/plugin_examples/wet_road/](../plugin_examples/wet_road/) | Race options, per-car grip, road queries, entity owners, view-only fading |
| [docs/plugin_examples/track_pieces/](../plugin_examples/track_pieces/) | Three track pieces with models, icons, surface and penalty callables |
| [docs/plugin_examples/views_and_sound/](../plugin_examples/views_and_sound/) | Lighting, models, a car renderer, a camera, a post-process pass, an overlay, a sound card, sound events, the menu song |

The plugins shipped with the game are in `game/plugins/` and use the same API: `split_screen`
(opponent driver, race container, seat views, binding pages), `boost` (sim, overlays, post-process,
dashboard wrap, rumble), `analog_steering` (tick values, controller sticks), `wide_dash` (overlays,
Display Options entries) and `quiet_intro` (a game file patched from code, the menu song hook).

## Where plugins live

The game searches, in this order:

1. `res://plugins/<folder>/` inside the game's own pack: the default plugins. They can be switched
   off but not removed.
2. `plugins/` beside the executable.
3. `user://plugins/` (Godot's user folder for the game).

`--plugins-dir=PATH` replaces 2 and 3 with that one folder (the game's own plugins are still found).
A scripted launch (`--input-script`, `--rpl`, `--rpl-play`, `--write-movie`, `--fixed-fps` or a
headless display) loads no plugins unless `--plugins-dir` is given, and keeps their data folders in a
temporary folder.

In each searched folder, every sub-folder with a `plugin.cfg` is a plugin. A `.pck` or `.zip` file
there is an archive whose plugins sit under `plugins/<folder>/` inside it; the game mounts it at
`res://` (so the plugin's folder becomes `res://plugins/<folder>/`). An archive is not mounted, and is
listed as broken, when one of its `plugins/<folder>/` names is already taken (by the game's own
plugins or an earlier archive), when it cannot be read, or when it has no `plugins/<folder>/plugin.cfg`.
Archives are mounted whether their plugins are on or off, and stay mounted (Godot cannot unmount).

The first plugin found with an id wins; a later one with the same id is listed with a problem and
never loads. Plugins put into the search folders while the game runs are found when the Plugins page
is opened (`PluginHost.discover_new`).

## API version and features

`plugin.cfg`'s `api` names the plugin API the plugin was written for. The game runs plugins from
`PluginHost.API_OLDEST` to `PluginHost.API_VERSION` (both 1 today). Finer-grained capabilities are
named features ([features.md](features.md)): list the ones a plugin needs in `requires`, and the game
skips the plugin, with a reason on the Plugins page, when it lacks one. A plugin can also check at run
time with `host.has_feature("name")` and `host.has_hook("name")`.
