---
name: stunts-plugins
description: "Rules for Modern Stunts plugin work. Use before writing or changing a plugin (game/plugins/, docs/plugin_examples/, a plugins/ folder), and before adding or changing plugin API in the core (game/modding/, its api/ groups, PluginHost hooks, any registry, SimPlugins, view or input code a plugin calls)."
---

# Stunts plugins

A plugin's behaviour lives entirely in its own folder. The core gains only general
plugin API that any plugin could use. This rule exists because split screen once
put about 1,330 lines of its own behaviour into 31 core scripts.

## Before you write code

0. Load the `plugin-api-design` skill now, with the Skill tool.
1. Read the guide page for the area: `docs/plugins/index.md` lists them.
2. Read the example for the group in `docs/plugin_examples/`. Each folder there
   is one small plugin for one group, plus one for the menus object. The race
   group has none: read `game/plugins/boost/`.
3. Look for an existing call or hook that does the job.
   `docs/plugins/stunts-plugin.md`, `hooks.md`, and `features.md` list them all.
4. If nothing fits, stop and tell the user which API is missing and why.
   Don't add it on your own. The user decides how the plugin system grows.
   The `plugin-api-design` skill says how to bring the request.

## Rules for plugin code

- Keep everything in the plugin's folder: scripts, pictures, sounds, and options.
- Reach the game only through the entry object's seven groups, the objects
  that hooks pass, and the "Core helpers plugins may call" table in
  `docs/plugins/data-and-services.md`. If you need anything else, the API is
  missing. Go back to step 4 above.
- Name files, never paths. Read the plugin's own files with `files`, load its
  other scripts with `files.load_script`, and write only to its data folder
  with `FilesApi.DATA`. Read game files with `game_files`.
- Read a setting with `settings.value(key)` each time you use it, and keep no
  copy. `_setting_changed` is only for work that must happen at once.
- Add nodes with `views.add_overlay` and `views.add_node`, and play sounds with
  `sound`, so that switch-off removes them.
- Race code (race hooks, routine wraps, and entity and attachment callbacks)
  reads and changes the race only through the `sim` that it gets.
- Test each refusable call's result. A refused call returns its failure value
  and logs a warning.
- Don't name a variable or method after a group or an entry object call,
  such as `files`, `race`, or `own_id`.
- Declare `layers` honestly in `plugin.cfg`. `sim` and `track` decide replays,
  high scores, race options, and live switching.
- Declare every core feature the plugin uses in `requires`.
- Wait for the next frame with `await NextFrame.of(get_tree())`, never with
  `process_frame` directly. The `frame_waits` test fails on a direct wait.

## Packs

A pack is several plugins in one folder, with one switch.

- The pack's `plugin.cfg` lists the plugin folders in `parts`. It has no `entry`.
- Each part is an ordinary plugin, and every rule here applies to it.
- If a part needs another part, name it in `depends`.

## Rules for core changes

When the user approves new plugin API:

- Make it general. Name it for what it does, not for the plugin that needs it.
  `set_race_container` is general. `set_split_screen` was not.
- Never name a plugin, its options, or its actions in core code or its
  comments. Search the diff for the plugin's id before you finish.
- Never test for one plugin in the core, for example by checking a plugin id
  or a launch flag that only one plugin sets. Give the core a public question
  instead, such as `RaceViewApi.human_opponent()`.
- Put the call in its group's script in `game/modding/api/`. Start it with
  `_off`, refuse through `_refuse`, and follow the rules in
  `plugin-api-design`.
- Make switch-off remove what the call makes. Add an undo callable with
  `_record.add`, or record the plugin's id as the owner in a registry. A new
  registry goes in `PluginHost.owner_registries`.
- Keep vanilla races the original's. `race.plugins` is null without race
  plugins, and every plugin path checks it. When you touch the simulation, run
  `ONLY="^(physics_opponent|opponent_intro)$" tools/run_tests.sh`.
- Keep the simulation deterministic. It runs at a fixed 20 Hz with no scene tree,
  no clock, no unseeded randomness, and nothing from the frame rate.
- Add a new hook to `PluginHost.HOOKS` with its kind, its arguments, and a `doc`
  string. Set `sim` when the hook can change the race.

## Finish

- Update the pages in `docs/plugins/` that are not generated, in the same change.
- Regenerate the reference pages: run `game/tools/plugin_docs.gd` headless,
  as `docs/tools.md` shows.
- Keep comments to two lines of at most 80 characters (CLAUDE.md).
- Run check_scripts. For an API change, run `ONLY="^plugins$"
  tools/run_tests.sh` and add the test plugin's cases for the area you
  changed.
- For a shipped plugin, run `game/tools/test_shipped_plugins.gd` with
  `ONLY_PLUGINS` set to its id. `run_tests.sh` does not pass that variable
  into its container, so use the headless command from CLAUDE.md with
  `-e ONLY_PLUGINS=<id>`.
- Run `ONLY="^core_names$" tools/run_tests.sh`. It fails on the plugin's id or
  action ids in core code. It skips option keys, so search the core for those.
