---
name: plugin-api-design
description: "Design rules for the Stunts Improved plugin API. Use before the plugin API rewrite, before you add or change any call, hook, feature, registry or plugin.cfg key that plugins use, and when you sort today's API into keep, change and drop. Load stunts-plugins as well."
---

# Plugin API design

The plugin API grew one request at a time. The rewrite gives it a planned shape,
and every later addition keeps that shape. The game will not run plugins in a
sandbox, so the API does not need to work across processes.

Load the `stunts-plugins` skill too. That skill owns the rules for plugin
folders, owners, core names, determinism tests, and the finish steps. This skill
does not repeat them.

## Principles

1. **One narrow entry object.** Each plugin gets one object, and that object is
   its whole view of the game. Today `StuntsPlugin` exposes the fields `host`
   (`PluginHost`), `game` (`Game`), and `info` (`PluginInfo`). Through them a
   plugin reaches `game.views`, `game.input`, `game.settings`, `host.sim`, and
   `host.loaded`. The new entry object offers calls in place of those fields.
2. **Files and data only through the API.** A plugin reads from its own folder
   and writes to its own data folder. It names a file by a name relative to one
   of these folders, never by a path. Today `StuntsPlugin._resolve` passes an
   absolute, `res://` or `user://` path through unchanged. `data_dir()` returns a
   raw `user://` path, and `jukebox` calls `DirAccess` on that path. Settings go
   through the option calls, never `game.settings`. Today `boost` calls
   `game.settings.forget`. Game files go through calls such as `game_file`,
   `add_file`, and `add_chunk`, never `GameFiles` or `ResFile`. A plugin's own
   scripts load through an API call as well. Today `minimap` calls
   `load(path("map_view.gd"))`.
3. **Explicit versions and deprecation.** `PluginHost.API_VERSION` and
   `API_OLDEST` are both 1. An addition gets a feature name in
   `PluginHost.FEATURES` and keeps the API version. A removal or a changed
   signature needs a new API version. A deprecated call keeps working until
   `API_OLDEST` rises above its version. It warns once per plugin per launch, and the generated
   docs mark it with the version that removes it. Ask the user whether the game
   still runs API 1 plugins after the rewrite.
4. **A deterministic simulation.** Every sim callable follows the rules in
   `docs/plugins/simulation.md`, under "The rules". Shape sim calls so that a
   plugin cannot break those rules. A sim callable gets race data, race options,
   and the recorded plugin bits. It gets no clock, no device, and no node.
5. **Ownership and live unload.** The entry object knows its plugin, so no call
   takes an owner argument. Today `game.views.add_pass(..., info.id, ...)` and
   `game.input.add_tick_value(..., info.id)` pass the owner explicitly. Make
   nodes, timers, sounds, and signal connections through the API. Then
   `PluginHost._unload` removes them without help from `_plugin_unloading`.
6. **Errors that say what went wrong.** A refused call returns a value that the
   plugin can test, such as `false`, `null`, `-1`, or an empty value. It logs one
   warning with the plugin's id, the call, and the reason, as `copy_car` does. A
   call after unload does nothing and warns, as `StuntsPlugin._switched_off`
   does. A plugin error never stops the game.

## Third-party plugins are off by default

A plugin in the game's own pack has `PluginInfo.is_default` set. It keeps the
`default_on` value from its `plugin.cfg`. Every other plugin is off until the player
switches it on, whatever its `plugin.cfg` says. Today `PluginHost.load_enabled`, `discover_new`, and
`load_waiting` all call `settings.plugin_enabled(info.id, info.default_on)`. So a
downloaded plugin with `default_on=true` loads without a question.

Before a player switches on a third-party plugin for the first time, the Plugins
page shows a warning. The warning lists what the `plugin.cfg` declares: its
layers and its requires. It also says whether the plugin changes races, as the
`sim` and `track` layers show. The warning states that a plugin can do anything
that the game can do.

Ask the user these questions:

- Does a new version that declares more show the warning again?
- How do tests and tools switch on plugins in a scripted launch with
  `--plugins-dir`, where nobody can answer a warning?

## Add API later

1. Do the steps in "Before you write code" in `stunts-plugins`. Search
   `docs/plugins/hooks.md`, `features.md`, and `stunts-plugin.md` for a call that
   already does the job.
2. Write the need as something the game does, not as something one plugin wants.
3. Answer these questions:
   - What must the plugin read, change, or be told about? What is the smallest
     call that gives it?
   - Can an existing call take a new key or argument instead?
   - Which layer and feature name cover it?
   - Does it change the race? A call that changes the race is a sim call. It
     must be deterministic, it goes into replays, and it makes the plugin a sim
     plugin.
   - What does unload remove?
   - Does it follow every principle above?
4. Stop and ask the user. Bring the need, the call's name and signature, your
   answers, and the cheaper choices you rejected. The user decides how the API
   grows. Do not add a call, hook, feature, or `plugin.cfg` key without a yes.
5. Name the call for what it does. `set_race_container` is a good name, and
   `set_split_screen` was not. Ask whether the name still makes sense if the
   plugin that asked for it did not exist.
6. Work on a feature branch, as CLAUDE.md says. Give the call the `##` comment
   that the generated page reads. Add a hook to `PluginHost.HOOKS` with its kind,
   args, and doc, and a feature to `PluginHost.FEATURES`.
7. Add cases to `game/tools/test_plugins.gd`. Test that unload removes what the
   call made. Test that a refused call warns and returns its failure value. Then
   do the "Finish" steps in `stunts-plugins`, which run the `plugins` and
   `core_names` jobs.
8. Run `game/tools/plugin_docs.gd` headless, as `docs/tools.md` shows. Update the
   guide page whose `Covers:` line names the script you changed.

## Audit today's API

The rewrite starts with an inventory of everything a plugin can touch:

- The public calls and fields of `StuntsPlugin` in
  `game/modding/stunts_plugin.gd`.
- Every entry of `PluginHost.HOOKS` and `PluginHost.FEATURES`, with each hook's
  argument types.
- The `plugin.cfg` keys that `PluginInfo.read` takes.
- Every registry call that plugins reach through `game` or `host`: `ViewRegistry`,
  `SoundRegistry`, `SimRegistry`, `TrackRegistry`, `InputRouter`, `Controllers`,
  `CarPaint`, `GameFiles`, and the tables of `Menus`.
- The table "Core helpers plugins may call" in `docs/plugins/data-and-services.md`.
- Direct engine and core use in `game/plugins/`, `docs/plugin_examples/` and
  `docs/plugin_sample/`. Search for `FileAccess`, `DirAccess`, `OS.`, `load(`,
  `ClassDB`, `Engine.`, `get_tree`, and core class names. A hit is a missing API
  call when a principle says that use goes through the API.

Give each item one row: its name, its file and symbol, the plugins that use it,
the principles it breaks, and a verdict.

- **Keep.** It follows every principle and has a general name.
- **Change.** The need is real, but the shape breaks a principle. Name the
  principle and a shape that follows it. For example, `data_dir()` returns a
  raw path, and registry calls take an `owner` argument.
- **Drop.** No plugin uses it and no general need calls for it, or a general
  call already covers it. Use by a single plugin is no reason to drop a call.

Show the table to the user before you change code. The user makes the final sort.
