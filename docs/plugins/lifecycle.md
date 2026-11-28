Covers: game/modding/plugin_host.gd, game/modding/stunts_plugin.gd, game/modding/api/plugin_record.gd, game/menu/menus.gd (remove_owner), game/menu/plugins_page.gd (agree_outside), game/main.gd (launch order, race notifications)

# Lifecycle

This page describes when the game switches a plugin on, runs its code, and takes it out again.

## At launch

`Game` starts in this order:

1. It reads the settings from `user://settings.cfg`, then sets up the window, the game files, the
   input, the game controllers, the screen and the sound.
2. The game finds every plugin ([index.md](index.md)).
3. In load order ([plugin-cfg.md](plugin-cfg.md#load-order)), it switches on each plugin that is
   on, has no problem, and has its `depends` loading. For each plugin:
   1. It loads the entry script, makes the entry object, and sets its seven groups.
   2. It adds the plugin's `data` and `data_below` folders as game file layers.
   3. It runs `_plugin_loaded()`.
   4. It joins every method named `_<hook>` to that hook at order 0, unless `add_hook` already
      joined that method. It skips this step when the plugin failed in `_plugin_loaded`. A
      `_<hook>` method that does not take the hook's arguments gets a warning and is not joined. An
      underscore method one or two letters from a hook's name gets a warning as a likely typo.
4. The game makes the menus, then runs the `menus_ready` hook (AWAIT). It awaits each plugin's
   callable in turn, in hook order, and gives each its own menus object.
5. The title, the intro and the menus run. Races come and go, and their hooks run as
   [hooks.md](hooks.md) describes.
6. At quit, the `game_quit` hook (CALL) runs once. Then the game empties the hooks and services and
   lets each entry object go.

So a plugin sets itself up in two places:

- `_plugin_loaded`: everything that does not need the menus. Add input actions here, because the
  game controllers and the Controls pages read them. Also add view entries, models, cameras,
  passes, sound cards, routine wraps, kinds, state objects and track pieces here, because a race
  reads them when it is made.
- `_menus_ready(menus)`: menu entries, screens, main menu buttons, and the main menu's picture and
  areas, all through the menus object ([menus.md](menus.md)). A plugin may keep that object for
  later, such as for a message from a menu entry.

The entry object is a plain `RefCounted`, with no node of its own and no `_process`. Its code runs
from three places:

- Its hooks.
- The callables it gives the game, such as menu entries, view entries, sound listeners and race
  kinds.
- Anything it sets up itself, such as a signal or a timer.

## Hooks

`PluginHost.HOOKS` declares each hook with a kind and arguments. [hooks.md](hooks.md) lists them
all. There are three kinds:

- **AWAIT**: the game awaits each callable in turn. `menus_ready` is the only one.
- **CALL**: the game calls each callable and never awaits it. CALL hooks can run every frame or
  every tick, so a callable must return at once.
- **FILTER**: the game passes a value through each callable in turn. The callable gets the value
  first, then the hook's other arguments. It returns the value, changed or as it was. The game
  passes over a callable that returns nothing or another type, with one warning. An int or float
  comes back as the type it went in as. In a bool filter, a callable that turns true into false
  ends the chain.

A method named `_<hook>` joins at order 0. `add_hook` joins any callable at any order, or moves a
hook method to another order:

```gdscript
func _race_frame(frame: Dictionary) -> void:   # joins race_frame at order 0
	pass

func _plugin_loaded() -> void:
	add_hook("race_frame", _race_frame, -10)    # moves it to order -10
	add_hook("race_end", func(about: Dictionary) -> void: log_info("ended"), 5)
```

Lower orders run first. Equal orders run in the order joined, which for the `_<hook>` methods is
load order. `add_hook` returns false, with a warning, for a name not in `HOOKS`, where it suggests
the nearest name, and for a callable that has joined already. `remove_hook(hook_name, fn)` takes a
callable out, and returns false when it had not joined.

The race hooks and `sim_event` change only outside a race: during one, `add_hook` and
`remove_hook` refuse them. A race takes the race hooks' callables when it is made, so joining or
leaving one changes the next race ([simulation.md](simulation.md)). A hook that is running goes on
with the list it started with.

## What switch-off removes

The entry object records everything that the plugin makes through it: hooks, services, game file
layers, options added from code, view entries, models, cameras, passes, pictures, overlays and scene
nodes, sound cards, listeners and playing sounds, input actions, tick values, routes, controller
lights and rumble, routine wraps, kinds, state objects, the opponent driver, track pieces, and menu
entries, screens and buttons. No call takes the plugin's id. Switch-off removes all of it, and gives
back each place that the plugin filled, such as the race container or the shading. Plugins can be
switched off in any order.

Two things stay: the plugin's data folder and its saved settings.

The game does not track what the plugin makes outside the API, such as a signal it connects or a
timer it starts. Undo those in `_plugin_unloading()`. Add nodes only with `views.add_overlay` and
`views.add_node`, which free them with their view.

A screen that the plugin builds on another plugin's screen, through `set_screen`'s `below`, keeps
that plugin's code in its own. List the other plugin in `depends`, so the game switches your plugin
off first.

## Switching on and off live

The Plugins page switches a plugin at once and saves the switch in `settings.cfg`, so the next
launch loads the same plugins.

### Switching on

1. Before the first plugin from outside the game switches on, the page shows the outside-plugin
   warning ([index.md](index.md#where-plugins-live)). Backing out leaves the plugin off.
2. The game reads `plugin.cfg` again and checks a changed `api` or `requires`. A changed `id` is a
   problem until the next launch.
3. It switches the plugin on as at launch, with a new entry object, its data layers,
   `_plugin_loaded` and `_<hook>` joins. It also switches on each plugin that is on and was waiting
   for this one as a dependency. A plugin switched on live comes last in load order, and its hooks
   run after the others' of the same order.
4. It runs the plugin's `menus_ready` callable with the menus that are already there.
5. If the plugin brings the sound card that the settings name, the game switches to that card. If
   the plugin joined `menu_song` or has a game file layer with the playing menu song's `.KMS` file,
   the menu song starts again.

### Switching off

The plugins that depend on this one go first, the last loaded first. They come back when this
plugin is switched on again. For each plugin, the game does this:

1. It runs `_plugin_unloading()`, while the groups still work. Save there.
2. It removes everything the entry object recorded ([above](#what-switch-off-removes)). View
   entries are rebuilt from the game's own, with the other plugins' layers. The game's own sound
   card comes back if the plugin's card was on. Removing the plugin's game file layers also removes
   its cars.
3. It lets the entry object go, and forgets what this launch gave the plugin: its failure, whether
   it became a race plugin, its pieces, and the options its code added.

Plugin code that still runs after this, such as a timer or a signal left behind, finds its calls
switched off. Each call then does nothing, warns, and returns its failure value. `own_id` and the
three log calls keep working.

The script stays loaded in Godot's cache. Static variables keep their values when the plugin is
switched on again, so reset them in `_plugin_loaded`. The game reads an edited script again only at
the next launch, but an edited `plugin.cfg` when the plugin is switched on. An archive stays mounted.

### Plugins that change races

A **race plugin** declares the `sim` layer, or becomes one through a `race` call other than
`add_piece`, a race hook, a `car_data` filter that changes a car, or a game file layer that changes
a car's, driver's or `GAME.PRE`'s race data. A **track plugin** declares the `track` layer or adds a
track piece. Replays record both kinds, their options are race options unless their spec says
otherwise ([options.md](options.md)), and a race plugin's races never enter the high score tables.

No plugin switches on during a race, and a race or track plugin switches off only outside one. The
Plugins page greys such a plugin with "switches only outside a race".

A replay recorded with other race or track plugins than the running ones offers to switch them. It
does so only when each recorded plugin is installed at its recorded version. The game saves the
switch in `settings.cfg`, as the Plugins page does, and shows the outside-plugin warning first when
the replay switches on a plugin from outside the game. Load REPLAY on the Replay Menu leaves the
race first, and the main menu loads the replay.

## Failing

A plugin that cannot work calls `fail(why)`:

```gdscript
func _plugin_loaded() -> void:
	_horn = files.load_sound("horn.wav")
	if _horn == null:
		fail("no horn.wav")
		return
```

`fail` removes what switch-off removes. The Plugins page shows "failed" and the reason. A race or
track plugin's race parts and actions stay, and keep working, until the race ends; its tick values
read 0 from the failure on. A failed race plugin still counts as one, so its races get no high
scores, and replays record its version with " failed" after it.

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
`race_end`. Nothing these hooks do changes the race. A plugin that needs to change the race is a race
plugin ([simulation.md](simulation.md)).
