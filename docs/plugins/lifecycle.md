Covers: game/modding/plugin_host.gd, game/modding/stunts_plugin.gd, game/modding/menu_changes.gd, game/menu/menus.gd (entry_call, entry_run), game/main.gd (launch order, race notifications)

# Lifecycle

This page describes when the game loads a plugin, runs its code, and takes it out again.

## At launch

`Game` starts in this order:

1. It reads the settings from `user://settings.cfg`, then sets up the window, the game files, the
   input router, the game controllers, the screen and the sound.
2. `PluginHost.discover` finds every plugin ([index.md](index.md)).
3. `PluginHost.load_enabled` copies `takes_over` settings. Then it loads, in load order
   ([plugin-cfg.md](plugin-cfg.md#load-order)), each plugin that is on, has no problem, and has
   its `depends` loading. For each plugin:
   1. It loads the entry script, makes one object, and sets `host`, `info` and `game`.
   2. It adds the plugin's `data` and `data_below` folders as game file layers.
   3. It runs `_plugin_loaded()`.
   4. It joins every method named `_<hook>` to that hook at order 0, unless `add_hook` already
      joined that method. It skips this step when the plugin failed in `_plugin_loaded`. A
      `_<hook>` method that does not take the hook's arguments gets a warning and is not joined. An
      underscore method one or two letters from a hook's name gets a warning as a likely typo.
4. The game makes the menus, then runs the `menus_ready` hook (AWAIT). It awaits each plugin's
   callable in turn, in hook order.
5. The title, the intro and the menus run. Races come and go, and their hooks run as
   [hooks.md](hooks.md) describes.
6. At quit, the `game_quit` hook (CALL) runs once. Then `PluginHost.shutdown` empties the hooks,
   services and registries and lets each plugin object go.

So a plugin sets itself up in two places:

- `_plugin_loaded`: everything that does not need the menus. Add input actions here, because the
  game controllers and the Controls pages read them. Also add view entries, models, cameras,
  passes, sound cards, sim routines, kinds, state and track pieces here, because a race reads them
  when it is made.
- `_menus_ready(menus)`: everything in the menus' tables, which are `Menus.screens`,
  `menu_buttons`, `options_buttons`, `extras`, `controls`, `display_options`, `main_picture` and
  `main_areas`.

The plugin object is a plain `RefCounted`, with no node of its own and no `_process`. Its code runs
from three places:

- Its hooks.
- The callables it gives the game, such as menu entries, view entries, sound listeners and sim
  kinds.
- Anything it sets up itself, such as a signal, a timer, or a node that it adds where a hook allows.

## Hooks

`PluginHost.HOOKS` declares each hook with a kind and arguments. [hooks.md](hooks.md) lists them
all. There are three kinds:

- **AWAIT** (`run_hook`): the host awaits each callable in turn. `menus_ready` is the only one.
- **CALL** (`call_hook`): the host calls each callable and never awaits it. CALL hooks can run every
  frame or every tick, so a callable must return at once.
- **FILTER** (`filter_hook`): the host passes a value through each callable in turn. The callable
  gets the value first, then the hook's other arguments. It returns the value, changed or as it
  was. The host passes over a callable that returns nothing or another type, with one warning. An
  int or float comes back as the type it went in as. In a bool filter, a callable that turns true
  into false ends the chain.

A method named `_<hook>` joins at order 0. `add_hook` joins any callable at any order:

```gdscript
func _race_frame(frame: Dictionary) -> void:   # joins race_frame at order 0
	pass

func _plugin_loaded() -> void:
	add_hook("race_frame", _race_frame, -10)    # joins it at order -10 instead
	add_hook("race_end", func(race: Dictionary) -> void: log_info("ended"), 5)
```

Lower orders run first. Equal orders run in the order joined, which for the `_<hook>` methods is
load order. `add_hook` returns false, with a warning, for a name not in `HOOKS`, and suggests the
nearest name. A callable joined twice runs twice. `remove_hook(name, callable)` takes it out.
`host.has_hook(name)` and `host.hook_kind(name)` tell you what the game has.

The host copies a hook's list when a callable joins or leaves. A hook that is running then goes on
with the list it started with. A race takes the sim hooks' callables when it is made, so joining or
leaving a sim hook changes the next race, never the running one ([simulation.md](simulation.md)).

## Ownership

Every entry a plugin puts in a registry is recorded with an owner. The entries are these:

- Hook callables, services and game file layers.
- Sim routine layers, entity and attachment kinds, state objects and track pieces.
- View entries, models, cameras, passes and pictures.
- Sound cards, sound listeners and playing sounds.
- Input actions, tick values, routes, player labels, controller lights and car colours.

The owner is the id given to the call. Without one, it is the plugin whose code runs now,
`PluginHost.acting`.

The host sets `acting` while it runs a plugin's code:

- Its `_plugin_loaded` and `_plugin_unloading`.
- A hook callable, a sim hook callable or a sound listener.
- A menu entry's `run`, `label` or `greyed` callable.
- A screen of `Menus.screens` that the plugin put there: its callable and the object's `run`.
- A callable of the view registry: an entry's `make`, a model's `make`, a camera's `place` and the
  race container's `make`.

It does not set `acting` in the plugin's own signal handlers, timers, tweens or deferred calls.
While an AWAIT callable or a screen awaits, other code can run with `acting` still naming that
plugin.

The calls on `StuntsPlugin` pass `info.id` themselves. When you call a registry directly, such as
`game.views`, `game.sounds`, `game.input`, `game.controllers` or `CarPaint`, pass `info.id` as the
owner:

```gdscript
game.views.add_camera({"id": "my.cam", "place": _place}, info.id)
game.sounds.on_event(RaceState.SOUND_CRASH, _crashed, info.id)
game.input.add_action("my.honk", {"label": "Horn", "keys": ["H"], "cosmetic": true, "owner": info.id})
```

## Menu table changes

Plugins change the menus' plain tables directly, without a call that names an owner. The tables are
`Menus.screens`, `menu_buttons`, `options_buttons`, `extras`, `controls`, `display_options`,
`main_picture` and `main_areas`. The host takes a snapshot of them before it runs plugin code that
can change them, and records the difference as that plugin's (`MenuChanges`). It does this around:

- The plugin's `_plugin_loaded`, once the menus exist.
- Its `menus_ready` callable.
- Each of its hook callables, except the sim hooks and those that run every frame or tick:
  `race_frame`, `seat_frame`, `input_frame`, `race_input`, `sim_event` and `track_point`.

Change the menus' tables only in those places. A change made anywhere else belongs to no plugin and
stays when the plugin goes.

To undo a plugin's changes, the host takes out the entries it added, puts back the entries it
replaced or removed, and sets back the fields it set on another plugin's entry. When a later plugin
changed the same thing again, the host gives that plugin's record the value from before. So plugins
can be switched off in any order.

A snapshot cannot see one thing: a callable that captured another plugin's callable, such as a
screen that wraps another plugin's screen, keeps calling it. List the other plugin in `depends`, so
the host switches your plugin off first.

## Switching on and off live

The Plugins page switches a plugin at once (`PluginHost.switch`) and saves the switch in
`settings.cfg`, so the next launch loads the same plugins.

### Switching on

1. The host reads `plugin.cfg` again and checks a changed `api` or `requires`. A changed `id` is a
   problem until the next launch.
2. It loads the plugin as at launch, with its data layers, `_plugin_loaded` and `_<hook>` joins. It
   also loads each plugin that is on and was waiting for this one as a dependency. A plugin
   switched on live comes last in load order, and its hooks run after the others' of the same order.
3. It runs the plugin's `menus_ready` callable with the menus that are already there.
4. If the plugin brings the sound card that the settings name, the game switches to that card. If
   the plugin joined `menu_song` or has a game file layer with the playing menu song's `.KMS` file,
   the menu song starts again.

### Switching off

The plugins that depend on this one go first, the last loaded first. They come back when this
plugin is switched on again. For each plugin, the host does this:

1. It runs `_plugin_unloading()`. Undo there what the host does not track, such as a signal you
   connected, a node you added to the tree yourself, a rumble you started, or a timer.
2. It undoes the plugin's menu table changes.
3. It removes every entry the plugin owns. View entries are rebuilt from the game's own, with the
   other plugins' wraps. The game's own sound card comes back if the plugin's card was on. Removing
   the plugin's game file layers also removes its cars. The host also removes the plugin's opponent
   driver, race container, sounds playing, and whatever holds its input actions.
4. It lets the object go. It sets `host` to null, and `info` forgets what this launch gave it: its
   failure, sim reason, pieces and the options its code declared.

Plugin code that still runs after this, such as a timer, a signal, or an object of the plugin left
behind, finds `host` null. The `StuntsPlugin` calls that need the host then warn and do nothing.

The script stays loaded in Godot's cache. Static variables keep their values when the plugin is
switched on again, so reset them in `_plugin_loaded`. The game reads an edited script again only at
the next launch, but an edited `plugin.cfg` when the plugin is switched on. An archive stays mounted.

### Plugins that change races

A plugin that counts for replays, or has track pieces, switches only outside a race. Such a plugin
has the `sim` or `track` layer, a sim reason, or a track piece. While a race is there, the race holds
its routines, so the Plugins page greys it with "switches only outside a race"
(`PluginHost.switch_problem`).

A replay recorded with other such plugins than the running ones offers to switch them. It does so
only when each recorded plugin is installed at its recorded version (`ReplayFile.plugin_switches`).
The game saves the switch in `settings.cfg`, as the Plugins page does. Load REPLAY on the Replay
Menu leaves the race first, and the main menu loads the replay (`Menus.play_pending`).

## Failing

A plugin that cannot work calls `fail(why)`:

```gdscript
func _plugin_loaded() -> void:
	horn = load_sound("horn.wav")
	if horn == null:
		fail("no horn.wav")
		return
```

The host removes the plugin's hooks, services, sim routine layers, menu changes, view, sound, input
action, controller and paint entries, and takes the plugin out of
`host.loaded`. The Plugins page shows "failed" and the reason.

The object itself stays, as `info.plugin`, so what is left stays too: its entity
and attachment kinds, state objects, game files and track pieces. The game refuses tracks with
its pieces, and the editor no longer offers them. A failed sim
plugin still counts as one, so its races get no high scores, and replays record its version with
" failed" after it.

To keep game files and track pieces out, call `fail` in `_plugin_loaded` before you register them.

## Notifications about races

`race_start`, `race_restart`, `race_resume`, `race_end` and `replay_start` are CALL hooks. Each gets
a read-only Dictionary with these keys:

| Key | Value |
|---|---|
| `track` | The track's name |
| `track_file` | The track's file, `""` for a replay or a track from the editor |
| `car` | The player's car id |
| `opponent` | 0 for none, else the driver 1-6 |
| `opponent_car` | The opponent's car id, `""` without an opponent |
| `replay` | True for a replay, the idle demo included |
| `demo` | True for the idle demo |
| `ticks` | `race_resume` and `race_end` only: the race's tick |
| `end_kind` | `race_end` only: 1 a crash, 2 into water, 3 the finish, 4 Esc, the time limit or a full replay buffer, 0 none |
| `finished` | `race_end` only: true for the finish |

`race_end` comes once after each `race_start`, `race_restart` and `race_resume`, with `replay`
false. It also comes after the idle demo, with `replay` and `demo` true. Other replays have no
`race_end`. Nothing these hooks do changes the race. A plugin that needs to change the race is a sim
plugin ([simulation.md](simulation.md)).
