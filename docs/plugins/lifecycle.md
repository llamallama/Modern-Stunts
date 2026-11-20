Covers: game/modding/plugin_host.gd, game/modding/stunts_plugin.gd, game/modding/menu_changes.gd, game/main.gd (launch order, race notifications)

# Lifecycle

## At launch

`Game` sets things up in this order:

1. The settings (`user://settings.cfg`), the window, the game files, the input router, the game
   controllers, the screen and the sound.
2. `PluginHost.discover`: every plugin found ([index.md](index.md#where-plugins-live)).
3. `PluginHost.load_enabled`: `takes_over` settings copied, then each plugin that is on, has no
   problem and has its `depends` loading, made in load order ([plugin-cfg.md](plugin-cfg.md#load-order)).
   For each plugin:
   1. Its entry script is loaded and one object made; `host`, `info` and `game` are set.
   2. Its `data` and `data_below` folders become game file layers.
   3. `_plugin_loaded()` runs.
   4. Every method named `_<hook>` joins that hook at order 0, unless that same method was already
      joined with `add_hook` (whose order is kept). Skipped when the plugin failed in `_plugin_loaded`.
      A `_<hook>` method that does not take the hook's arguments warns and is not joined; an
      underscore method a letter or two from a hook's name warns as a likely typo.
4. The menus are made, then the `menus_ready` hook runs (AWAIT): each plugin's callable is awaited
   in turn, in hook order.
5. The title, the intro, the menus. Races come and go; their hooks run as described in
   [hooks.md](hooks.md).
6. At quit: the `game_quit` hook (CALL) once, then `PluginHost.shutdown`: the hooks, services and
   registries are emptied and each plugin object is let go.

So a plugin's setup has two places:

- `_plugin_loaded`: everything that does not need the menus. Input actions must be added here (the
  controllers and the Controls pages read them), as should view entries, models, cameras, passes,
  sound cards, sim routines, kinds, state and track pieces, all of which a race reads when it is made.
- `_menus_ready(menus)`: anything in the menus' tables (`Menus.screens`, `options_buttons`, `extras`,
  `controls`, `display_options`, `main_picture`, `main_areas`).

The plugin object is a plain `RefCounted`: it has no node of its own and no `_process`. Its code runs
from its hooks, from callables it gives the game (menu entries, view entries, sound listeners, sim
kinds), and from anything it sets up itself (a signal, a timer, a node it adds where a hook allows).

## Hooks

Each hook is declared in `PluginHost.HOOKS` with a kind and arguments; [hooks.md](hooks.md) lists
them all. There are three kinds:

- **AWAIT** (`run_hook`): each callable awaited in turn. Only `menus_ready` today.
- **CALL** (`call_hook`): each callable called, never awaited. Cheap enough to run every frame or
  every tick; a callable must return at once.
- **FILTER** (`filter_hook`): a value passed through each callable in turn. The callable gets the
  value first, then the hook's other arguments, and returns the value, changed or as it was. A
  callable that returns nothing or another type is passed over (warned once); an int or float comes
  back as the type it went in as. In a bool filter, turning true into false ends the chain.

Joining:

```gdscript
func _race_frame(frame: Dictionary) -> void:   # joins race_frame at order 0
	pass

func _plugin_loaded() -> void:
	add_hook("race_frame", _race_frame, -10)    # or join it yourself, earlier than order 0
	add_hook("race_end", func(race: Dictionary) -> void: log_info("ended"), 5)
```

`add_hook(name, callable, order)` joins with any callable at any order (lower runs first; equal
orders run in the order joined, which is load order for the automatic joins). It warns and returns
false for a name not in `HOOKS`, with a "did you mean" for a near miss. The same callable joined twice
runs twice. `remove_hook(name, callable)` takes it out again. `host.has_hook(name)` and
`host.hook_kind(name)` say what the game has.

Hook lists are copied when changed, so a hook that is running when a callable joins or leaves goes on
with the list it started with. The sim hooks go further: a race takes their callables when it is
made, so joining or leaving changes the next race, never the running one
([simulation.md](simulation.md)).

## Ownership

Every entry a plugin puts in a registry is recorded with an owner: a hook's callable, a service, a
sim routine layer, an entity or attachment kind, a state object, a track piece, a view entry, model,
camera, pass or picture, a sound card, listener or playing sound, an input action, tick value, route or
player label, a controller light, a car colour, a game file layer. The owner is the id given to the
call, else the plugin whose code is running now (`PluginHost.acting`).

`acting` is set while the host runs a plugin's `_plugin_loaded`, `_plugin_unloading`, a hook's
callable, a sound listener, a sim hook's callable, or a menu entry's `run`, `label` or `greyed`
callable. It is not set in a plugin's own signal handlers, timers, tweens, deferred calls or in the
callables the view registry calls (an entry's `make`, a model's `make`, a camera's `place`). While an
AWAIT callable awaits, other code may run with `acting` still naming it.

The calls on `StuntsPlugin` pass `info.id` themselves. When calling a registry directly
(`game.views`, `game.sounds`, `game.input`, `game.controllers`, `CarPaint`), pass `info.id` as the
owner, as the examples do:

```gdscript
game.views.add_camera({"id": "my.cam", "place": _place}, info.id)
game.sounds.on_event(RaceState.SOUND_CRASH, _crashed, info.id)
game.input.add_action("my.honk", {"label": "Horn", "keys": ["H"], "cosmetic": true, "owner": info.id})
```

## Menu table changes

The menus' plain tables (`Menus.screens`, `menu_buttons`, `options_buttons`, `extras`, `controls`,
`display_options`, `main_picture`, `main_areas`) are changed directly, not through calls that name an
owner. The host takes a snapshot of them before a plugin's code that may change them runs (its
`_plugin_loaded` once the menus exist, its `menus_ready` callable, and each of its hook callables but
those that run every frame or tick: `race_frame`, `seat_frame`, `input_frame`, `race_input`,
`sim_event`, `track_point` and the sim hooks) and records the difference as that plugin's
(`MenuChanges`). Change the menus' tables only in those places, or the change is nobody's and stays
when the plugin goes.

Undoing a plugin's changes takes out entries it added, puts back entries it replaced or removed and
sets back fields it set on another's entry. When a later plugin changed the same thing again, that
plugin's record is given the value from before, so plugins can be switched off in any order. One
thing a snapshot cannot see: a callable that captured another plugin's (a screen wrapping another
plugin's screen) keeps calling it. Such a plugin should list the other in `depends`, so it is
switched off first.

## Switching on and off live

The Plugins page switches a plugin at once (`PluginHost.switch`) and saves the switch in
`settings.cfg`, so the next launch loads the same set.

### Switching on

`plugin.cfg` is read again (a changed `api` or `requires` is checked; a changed `id` is a problem
until the next start). The plugin, and any plugin on that was waiting for it as a dependency, is
made as at launch: data layers, `_plugin_loaded`, the `_<hook>` joins. A plugin switched on live comes
last in load order, and its hooks after the others' of the same order. Then its `menus_ready`
callable runs with the menus already there. If it brings the sound card the settings name, the game
switches to it; if it joined `menu_song`, the menu song starts again through it.

### Switching off

The plugins that depend on it go first (the last loaded first); they come back when it is switched on
again. For each:

1. `_plugin_unloading()` runs. Undo here what the host does not hold: a signal you connected, a node
   you added to the tree yourself, a rumble you started, a timer.
2. Its menu table changes are put back.
3. Every entry it owns goes: hooks, services, sim routine layers, entity and attachment kinds, state
   objects and the opponent driver, track pieces, view entries (rebuilt from the game's with the
   other plugins' wraps), models, cameras, passes, pictures and the race container, sound cards,
   listeners and its sounds playing (the game's own card back if its card was on), input actions and
   what holds them, tick values, routes and player labels, controller lights, new car colours, game
   file layers (and with them its cars).
4. The object is let go: `host` is set to null, and its `info` forgets what this launch gave it (its
   failure, sim reason, pieces and the options its code declared).

Code of a plugin that still runs after this (a timer, a signal, an object of it left behind) finds
`host` null; the `StuntsPlugin` calls that need the host then warn and do nothing.

The script stays loaded in Godot's cache: static variables keep their values when the plugin is
switched on again (reset them in `_plugin_loaded`), and an edited script is read again only at the
next launch (an edited `plugin.cfg` at once). An archive stays mounted.

### Plugins that change races

A plugin that counts for replays (layers `sim` or `track`, a sim reason) or has track pieces switches
only outside a race (`PluginHost.switch_problem`: "switches only outside a race"); the Plugins page
greys it while a race is there, since the race holds its routines.

## Failing

A plugin that cannot work calls `fail(why)`:

```gdscript
func _plugin_loaded() -> void:
	horn = load_sound("horn.wav")
	if horn == null:
		fail("no horn.wav")
		return
```

The host takes it out: its hooks, services and sim routine layers go, and it leaves `host.loaded`.
The Plugins page shows "failed" and the reason. The object itself stays (`info.plugin`), so whatever
else it registered stays too: its entity and attachment kinds, state objects, game files, view and
sound entries, input actions and track pieces (whose tracks are then refused, and which leave the
editor). A failed sim plugin still counts as one (no high scores), and replays record its version
with " failed" after it. Failing in `_plugin_loaded` before registering anything is the clean way.

## Notifications about races

`race_start`, `race_restart`, `race_resume`, `race_end` and `replay_start` are CALL hooks with a
read-only Dictionary: `track`, `track_file`, `car`, `opponent` (0 none, else the driver 1-6),
`opponent_car`, `replay` and `demo`; `race_end` adds `end_kind` (1 crash, 2 into water, 3 finish,
4 Esc, the time limit or a full replay buffer; 0 none), `finished` and `ticks`, and `race_resume` adds
`ticks`. `race_end` comes once after each `race_start`, `race_restart` and `race_resume`. Nothing done
in them changes the race; a plugin that needs to change it is a sim plugin.
