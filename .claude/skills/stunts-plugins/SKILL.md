---
name: stunts-plugins
description: "Rules for Stunts Improved plugin work. Use before writing or changing a plugin (game/plugins/, docs/plugin_examples/, docs/plugin_sample/, a plugins/ folder), and before adding or changing plugin API in the core (game/modding/, PluginHost hooks, any registry, SimPlugins, view or input code a plugin calls)."
---

# Stunts plugins

A plugin's behaviour lives entirely in its own folder. The core gains only general
plugin API that any plugin could use. This rule exists because split screen once
put about 1,330 lines of its own behaviour into 31 core scripts.

## Before you write code

1. Read the guide page for the area: `docs/plugins/index.md` lists them.
2. Look for an existing hook, filter, registry, or service that does the job.
   `docs/plugins/hooks.md`, `features.md`, and `stunts-plugin.md` list them all.
3. If nothing fits, stop and tell the user which API is missing and why.
   Don't add it on your own. The user decides how the plugin system grows.

## Rules for core changes

When the user approves new plugin API:

- Make it general. Name it for what it does, not for the plugin that needs it.
  `set_race_container` is general. `set_split_screen` was not.
- Never name a plugin, its options, or its actions in core code or its
  comments. Search the diff for the plugin's id before you finish.
- Never test for one plugin in the core, for example by checking a plugin id
  or a launch flag that only one plugin sets. Give the core a public question
  instead, such as `TrackView.human_opponent()`.
- Record an owner for every registry entry: the given owner, else
  `PluginHost.acting`. A new registry needs its `remove_owner` called from
  `PluginHost._unload`, so switching a plugin off live cleans it up.
- Guard every new `StuntsPlugin` call against a switched-off plugin, as the
  existing calls do.
- Keep vanilla races the original's. `race.plugins` is null without sim plugins,
  and every plugin path checks it. When you touch the simulation, run
  `ONLY="^(physics_opponent|opponent_intro)$" tools/run_tests.sh`.
- Keep the simulation deterministic. It runs at a fixed 20 Hz with no scene tree,
  no clock, no unseeded randomness, and nothing from the frame rate.
- Add a new hook to `PluginHost.HOOKS` with its kind, its arguments, and a `doc`
  string. Set `sim` when the hook can change the race.

## Rules for plugin code

- Keep everything in the plugin's folder: scripts, pictures, sounds, and options.
- Declare `layers` honestly in `plugin.cfg`. `sim` and `track` decide replays,
  high scores, race options, and live switching.
- Declare every core feature the plugin uses in `requires`.
- Read only public API. If you need a private field, the API is missing.
  Go back to step 3 above.
- Wait for the next frame with `await NextFrame.of(get_tree())`, never with
  `process_frame` directly. The `frame_waits` test fails on a direct wait.

## Finish

- Update the pages in `docs/plugins/` that are not generated, in the same change.
- Regenerate the reference pages: run `game/tools/plugin_docs.gd` headless,
  as `docs/tools.md` shows.
- Keep comments to two lines of at most 80 characters (CLAUDE.md).
- Run check_scripts, then `ONLY="^plugins$" tools/run_tests.sh`, and add the
  test for the area you changed.
- Run `ONLY="^core_names$" tools/run_tests.sh`. It fails on the plugin's id or
  action ids in core code. It skips option keys, so search the core for those.
