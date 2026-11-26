---
name: plugin-api-design
description: "Design rules for the Stunts Improved plugin API. Use before the plugin API rewrite, before you add or change any call, hook, feature, registry or plugin.cfg key that plugins use, and when you sort today's API into keep, change and drop. Load stunts-plugins as well."
---

# Plugin API design

The plugin API grew one request at a time. The rewrite gives it a planned shape,
and every later addition keeps that shape. These rules leave room for a sandbox
later without a second rewrite. They do not build one.

Load the `stunts-plugins` skill too. That skill owns the rules for plugin
folders, owners, core names, determinism tests and the finish steps. This skill
does not repeat them.

## Why every access goes through the API

GDScript has no permission system. Any plugin can call `OS`, `FileAccess`,
`DirAccess`, `load()`, `ClassDB`, `Engine` and every core class directly. Real
isolation needs a separate runtime that runs the plugin and talks to the game
through the API alone. Such a runtime can host the same plugins only when they
depend on API calls and on nothing else. Design every call as if that runtime
already existed.

The rewrite does not include the sandbox. Do not build one. Never write that the
new API isolates plugins, in code, docs or the Plugins page.

## Principles

1. **One narrow entry object.** Each plugin gets one object, and that object is
   its whole view of the game. Today `StuntsPlugin` exposes the fields `host`
   (`PluginHost`), `game` (`Game`) and `info` (`PluginInfo`). Through them a
   plugin reaches `game.views`, `game.input`, `game.settings`, `host.sim` and
   `host.loaded`. The new entry object offers calls in place of those fields.
2. **Files and data only through the API.** A plugin reads from its own folder
   and writes to its own data folder. It names a file by a name relative to one
   of these folders, never by a path. Today `StuntsPlugin._resolve` passes an
   absolute, `res://` or `user://` path through unchanged. `data_dir()` returns a
   raw `user://` path, and `jukebox` calls `DirAccess` on that path. Settings go
   through the option calls, never `game.settings`. Today `boost` calls
   `game.settings.forget`. Game files go through calls such as `game_file`,
   `add_file` and `add_chunk`, never `GameFiles` or `ResFile`. A plugin's own
   scripts load through an API call as well. Today `minimap` calls
   `load(path("map_view.gd"))`.
3. **Needs declared in `plugin.cfg`.** `layers` and `requires` stay. Add
   permissions that a player reads in the warning. Each permission names one kind
   of access in words a player understands. The API refuses a call whose
   permission is not declared, so a plugin cannot use access that its
   `plugin.cfg` does not list.
4. **Plain values and handles.** Pass and return `int`, `float`, `bool`,
   `String`, `PackedByteArray`, and arrays and dictionaries of these. When a
   plugin must refer to something that lives in the game, such as a playing sound
   or a node in the race scene, return a handle. A handle is an opaque id that
   only the API's own calls accept. Never give a plugin a core class or an engine
   node. Today the sim hooks pass `Race`, `menus_ready` passes `Menus`, `input_frame`
   passes `InputRouter` and `track_point` passes `TrackMap.Hit`. The `boost`
   plugin reads `CarSim` fields such as `car.state.fps`.
5. **Drawing as a known exception.** Overlays, models, cameras and shader passes
   use Godot types today. Keep those types behind one documented boundary. Ask
   the user about each case. Do not let engine types spread into other calls.
6. **Explicit versions and deprecation.** `PluginHost.API_VERSION` and
   `API_OLDEST` are both 1. An addition gets a feature name in
   `PluginHost.FEATURES` and keeps the API version. A removal or a changed
   signature needs a new API version. A deprecated call keeps working until
   `API_OLDEST` passes it. It warns once per plugin per launch, and the generated
   docs mark it with the version that removes it. Ask the user whether the game
   still runs API 1 plugins after the rewrite.
7. **A deterministic simulation.** Every sim callable follows the rules in
   `docs/plugins/simulation.md`, under "The rules". Shape sim calls so that a
   plugin cannot break those rules. A sim callable gets race data, race options
   and the recorded plugin bits. It gets no clock, no device and no node.
8. **Ownership and live unload.** The entry object knows its plugin, so no call
   takes an owner argument. Today `game.views.add_pass(..., info.id, ...)` and
   `game.input.add_tick_value(..., info.id)` pass the owner explicitly. Make
   nodes, timers, sounds and signal connections through the API. Then
   `PluginHost._unload` removes them without help from `_plugin_unloading`.
9. **Errors that say what went wrong.** A refused call returns a value that the
   plugin can test, such as `false`, `null`, `-1` or an empty value. It logs one
   warning with the plugin's id, the call and the reason, as `copy_car` does. A
   refused permission names the `plugin.cfg` entry that is missing. A call after
   unload does nothing and warns, as `StuntsPlugin._switched_off` does. A plugin
   error never stops the game.

## Sandbox-ready checks

Put every call, hook argument and `plugin.cfg` key through these questions. A
design passes only when every answer is yes.

1. Can another process serve the call with plain data alone? Arguments and
   results are values or handles. A callable passes this check when it takes and
   returns plain data.
2. Does the plugin name files only relative to its own folder or its data folder?
   No `res://`, no `user://`, no absolute path and no `..`.
3. Does the plugin reach the game only through its entry object? It uses no
   `game`, no `host`, no registry, no autoload and no core `class_name`.
4. Does `plugin.cfg` declare the access in `layers`, `requires` or a permission?
5. Does unload undo everything the call made, with no code from the plugin?
6. For a sim call, does every machine, frame rate and replay give the same
   result?
7. Can the API check the call before it runs, instead of trusting the plugin?

## Third-party plugins are off by default

A plugin in the game's own pack has `PluginInfo.is_default` set. It keeps the
`default_on` value from its `plugin.cfg`. Every other plugin is off until the player
switches it on, whatever its `plugin.cfg` says. Today `PluginHost.load_enabled`, `discover_new` and
`load_waiting` all call `settings.plugin_enabled(info.id, info.default_on)`. So a
downloaded plugin with `default_on=true` loads without a question.

Before a player switches on a third-party plugin for the first time, the Plugins
page shows a warning. The warning lists what the `plugin.cfg` declares: its
layers, its requires and its permissions. It also says whether the plugin changes
races, as the `sim` and `track` layers show. The warning states that the game does not
enforce these declarations. A GDScript plugin can do anything that the game can
do.

Ask the user these questions:

- Does a new version that declares more show the warning again?
- How do tests and tools switch on plugins in a scripted launch with
  `--plugins-dir`, where nobody can answer a warning?

## Adding API later

1. Do the steps in "Before you write code" in `stunts-plugins`. Search
   `docs/plugins/hooks.md`, `features.md` and `stunts-plugin.md` for a call that
   already does the job.
2. Write the need as something the game does, not as something one plugin wants.
3. Answer these questions:
   - What must the plugin read, change, or be told about? What is the smallest
     call that gives it?
   - Can an existing call take a new key or argument instead?
   - Which layer, feature name and permission cover it?
   - Does it change the race? A call that changes the race is a sim call. It
     must be deterministic, it goes into replays, and it makes the plugin a sim
     plugin.
   - What does unload remove?
   - Does it pass every sandbox-ready check?
4. Stop and ask the user. Bring the need, the call's name and signature, your
   answers, and the cheaper choices you rejected. The user decides how the API
   grows. Do not add a call, hook, feature, permission or `plugin.cfg` key
   without a yes.
5. Name the call for what it does. `set_race_container` is a good name, and
   `set_split_screen` was not. Ask whether the name still makes sense if the
   plugin that asked for it did not exist.
6. Work on a feature branch, as CLAUDE.md says. Give the call the `##` comment
   that the generated page reads. Add a hook to `PluginHost.HOOKS` with its kind,
   args and doc, and a feature to `PluginHost.FEATURES`.
7. Add cases to `game/tools/test_plugins.gd`. Test that unload removes what the
   call made. Test that a refused call warns and returns its failure value. Then
   do the "Finish" steps in `stunts-plugins`, which run the `plugins` and
   `core_names` jobs.
8. Run `game/tools/plugin_docs.gd` headless, as `docs/tools.md` shows. Update the
   guide page whose `Covers:` line names the script you changed.

## Auditing a call

The rewrite starts with an inventory of everything a plugin can touch:

- The public calls and fields of `StuntsPlugin` in
  `game/modding/stunts_plugin.gd`.
- Every entry of `PluginHost.HOOKS` and `PluginHost.FEATURES`, with each hook's
  argument types.
- The `plugin.cfg` keys that `PluginInfo.read` takes.
- Every registry call that plugins reach through `game` or `host`: `ViewRegistry`,
  `SoundRegistry`, `SimRegistry`, `TrackRegistry`, `InputRouter`, `Controllers`,
  `CarPaint`, `GameFiles` and the tables of `Menus`.
- The table "Core helpers plugins may call" in `docs/plugins/data-and-services.md`.
- Direct engine and core use in `game/plugins/`, `docs/plugin_examples/` and
  `docs/plugin_sample/`. Search for `FileAccess`, `DirAccess`, `OS.`, `load(`,
  `ClassDB`, `Engine.`, `get_tree` and core class names. Each hit is an API call
  that is missing.

Give each item one row: its name, its file and symbol, the plugins that use it,
the checks it fails and a verdict.

- **Keep.** It passes every sandbox-ready check and has a general name.
- **Change.** The need is real, but the shape fails a check. Name the check and a
  shape that passes it. Three examples from today follow. `data_dir()` returns
  a raw path. The sim hooks pass `Race`. Registry calls take an `owner`
  argument.
- **Drop.** No plugin uses it and no general need calls for it, or a general
  call already covers it. Use by a single plugin is no reason to drop a call.

Show the table to the user before you change code. The user makes the final sort.
