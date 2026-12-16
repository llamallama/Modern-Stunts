---
name: plugin-api-design
description: "Design rules for the Modern Stunts plugin API. Use before you add or change any call, group, hook, feature, passed object or plugin.cfg key that plugins use. Load stunts-plugins as well."
---

# Plugin API design

The plugin API has a planned shape. Every addition keeps it. The game does not
run plugins in a sandbox, so the API does not need to work across processes.

Load the `stunts-plugins` skill too. That skill owns the rules for plugin
folders, core names, determinism tests, and the finish steps. This skill does
not repeat them.

## The shape

Each plugin gets one object, the entry object (`StuntsPlugin`, in
`game/modding/stunts_plugin.gd`). It is the plugin's whole view of the game.
It has seven groups, each a script in `game/modding/api/`:

- `files`: the plugin's own folder, read-only, and its data folder.
- `settings`: its settings and the options on its settings screen.
- `game_files`: layers over the original's files, cars, and colors.
- `views`: entries, cameras, passes, pictures, models, nodes, and shading.
- `sound`: sound cards, sound events, sounds, music, and notes.
- `input`: actions, tick values, routes, and controllers.
- `race`: routine wraps, entity and attachment kinds, and track pieces.

The hooks pass the other objects. `_menus_ready` passes a `MenusApi`.
`_input_frame` passes an `InputFeedApi`. Race code gets a `SimApi`, and
`_race_input` and the opponent driver get a `SimView`. A race container and
the race view entries get a `RaceViewApi`. `docs/plugins/stunts-plugin.md`
lists every call. `game/tools/plugin_docs.gd` generates that page from the
`##` comments.

A new call goes into the group that owns its area. A new group or passed
object needs the user's yes.

## Rules for every call

1. **No owner argument.** The entry object knows its plugin. Each group holds
   the plugin's `PluginRecord` and records the plugin as the owner of
   everything that a call makes.
2. **Switch-off removes it.** Switching the plugin off removes everything that
   it made through the API, except its data folder and saved settings. A call
   either adds an undo callable with `_record.add(undo)`, or adds to a registry
   that `PluginHost._unload` clears with `remove_owner`. `fail` removes the
   same things, except that a race or track plugin's race parts and actions
   stay until the race ends, and its tick values read 0.
3. **A refused call says so.** A call refuses only in the cases that its `##`
   comment names. It returns the failure value given there, such as `false`,
   `null`, `-1`, `{}`, or `Color(0, 0, 0, 0)`. It logs one warning through the
   group's `_refuse`: `[<id>] <group>.<call>: <reason>`. A false or empty
   answer that is normal logs nothing, and its comment marks it "(no
   warning)". A plugin error never stops the game.
4. **After switch-off**, a call does nothing, warns, and returns its failure
   value. A group call checks this with `_off`, and an entry object call with
   `_switched_off`. `own_id` and the three log
   calls keep working.
5. **Names, never paths.** A file is named relative to the plugin's folder,
   its data folder, or the game files. `name_problem` in `api/api_group.gd`,
   the groups' base, refuses an empty
   name, a slash or a scheme at the start, a backslash, and a `.` or `..` part.
   No call returns a path. Game file names also refuse a `/`.
6. **What a call acts on comes first**: a device, car, seat, source, or menu.
   Then the id of what the call adds or names, then its spec. A callback gets
   `sim` first, then its thing, then cars. A filter hook takes the value that
   it returns first. Devices, cars, and seats count from 0.
7. **Ids and names.** A string that the plugin picks for what it adds, and a
   number that the game gives a thing, end in `_id`. A string for something the
   game has ends in `_name`. A setting is `key`, a file `name`, a car number
   `car`, and a car in the game files `car_id`.
8. **`add_` refuses an empty or taken id**, taken by any plugin. A setting's
   key and a track piece's id belong to the plugin alone.
9. **A place-filling `set_` lets go on an empty value** (`Callable()`, `{}`,
   `[]`, `""`, or `null`). It refuses while another plugin holds the place,
   through `_held_by_other`. Every other `set_` call sets a value.
10. **Race code goes through `sim`.** It gets race data, race options, and the
    recorded plugin bits. It gets no clock, controller, or node. Every sim
    call follows "The rules" in `docs/plugins/simulation.md`. A race without
    a race plugin makes no `SimApi`.
11. **Passed types** (`StuntsSprite`, `CarData`, `Dashboard`, and the rest in
    `docs/plugins/data-and-services.md`) give a plugin the members that
    `docs/plugins/` documents, and no others.

A call that repeats another call, a hook, a `plugin.cfg` key, or a one-line
Godot call is not added. That is why `tag`, `read_json`, `settings.forget`,
and the `takes_over` key are gone.

## Packs

A pack runs no code. Its parts make the API calls and own what they make.

## Versions

`PluginHost.API_VERSION` and `API_OLDEST` are both 1. An addition gets a
feature name in `PluginHost.FEATURES` and keeps the API version. A removal or
a changed signature needs the user's yes, because once plugins are released
it needs a new API version.

## Outside plugins start switched off

The game's own plugins (`PluginInfo.is_default`) follow `default_on` from
their `plugin.cfg`. So does a plugin in a folder that `--plugins-dir` names,
since `PluginInfo.agreed` is set for it. Every other plugin starts switched
off. The first time the player switches on any such plugin, the Plugins page
shows one warning, and the `[warnings] outside_plugins` setting keeps the
answer. Change these rules only after the user says yes.

## Add API

1. Do the steps in "Before you write code" in `stunts-plugins`. Search
   `docs/plugins/stunts-plugin.md`, `hooks.md`, and `features.md` for a call
   that does the job already.
2. Write the need as something the game does, not as something one plugin
   wants.
3. Answer these questions:
   - What must the plugin read, change, or be told about? What is the smallest
     call that gives it?
   - Can an existing call take a new key or argument instead?
   - Which group, hook object, and feature name cover it?
   - Does it change the race? Then it is a `sim` or `race` call. It must be
     deterministic, it goes into replays, and it makes a race plugin.
   - What does switch-off remove, and what does `fail` keep until the race
     ends?
   - Which cases does it refuse, and what is its failure value?
   - Does it follow every rule above?
4. Stop and ask the user. Bring the need, the call's name and signature, your
   answers, and the cheaper choices you rejected. Do not add a call, group,
   hook, feature, or `plugin.cfg` key without a yes.
5. Name the call for what it does. `set_race_container` is a good name, and
   `set_split_screen` was not. Ask whether the name still makes sense if the
   plugin that asked for it did not exist.
6. Work on a feature branch, as CLAUDE.md says. Give the call a `##` comment
   that names its refusals and its failure value. Add a hook to
   `PluginHost.HOOKS` with its kind, args, and doc, and a feature to
   `PluginHost.FEATURES`.
7. Add cases to the test plugin in `game/tools/test_plugins.gd`. Test that
   switch-off removes what the call made. Test that each refusal warns and
   returns its failure value. Then do the "Finish" steps in `stunts-plugins`.
8. Run `game/tools/plugin_docs.gd` headless, as `docs/tools.md` shows. Update
   the guide page whose `Covers:` line names the script that you changed.
