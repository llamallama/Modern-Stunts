Covers: game/modding/plugin_host.gd, game/modding/stunts_plugin.gd, game/modding/api/plugin_record.gd, game/menu/menus.gd (remove_owner), game/menu/plugins_page.gd (agree_outside, the listed plugins), game/main.gd (launch order, race notifications)

# Lifecycle

This page says when the game switches a plugin on, when it runs the plugin's code, and when it takes
the plugin out again.

## At launch

`Game` starts in this order:

1. It reads the settings from `user://settings.cfg`. Then it sets up the window, the game files, the
   input, the game controllers, the screen, and the sound.
2. It finds every plugin ([index.md](index.md#where-plugins-live)).
3. In load order ([plugin-cfg.md](plugin-cfg.md#load-order)), it switches on each plugin that is
   on, has no problem, and has all its `depends` plugins loading. For each plugin, it does this:
   1. It loads the entry script, makes the entry object, and sets the object's seven groups.
   2. It adds the plugin's `data` and `data_below` folders as game file layers.
   3. It runs `_plugin_loaded()`.
   4. It joins each method named `_<hook>` to that hook at order 0, unless `add_hook` joined the
      method already. It skips this step when the plugin failed in `_plugin_loaded`.
4. It makes the menus. Then it runs the `menus_ready` hook, and gives each plugin a menus object of
   its own.
5. The title, the intro, and the menus run. Races come and go, and their hooks run as
   [hooks.md](hooks.md) describes.
6. At quit, the `game_quit` hook runs once. Then the game empties the hooks and the services, and
   lets each entry object go. `_plugin_unloading` does not run at quit, so save in `_game_quit`.

When the game joins `_<hook>` methods, the log warns about two mistakes:

| Mistake | What else happens |
|---|---|
| A `_<hook>` method does not take the hook's arguments. | The method does not join the hook. |
| An underscore method is one or two letters away from a hook's name. | The warning names the hook. |

## Where to set up

A plugin sets itself up in two places:

| Place | What to set up there |
|---|---|
| `_plugin_loaded()` | Everything that does not need the menus. Add input actions here, because the game controllers and the Controls pages read them. Add view entries, models, cameras, passes, sound cards, routine wraps, kinds, state objects, and track pieces here too, because a race reads them when the game makes it. |
| `_menus_ready(menus)` | Menu entries, screens, main menu buttons, and the main menu's picture and areas, all through the menus object ([menus.md](menus.md)). A plugin may keep the menus object for later, for example to show a message from a menu entry. |

## Where plugin code runs

The entry object is a plain `RefCounted`. It has no node of its own and no `_process`. Its code runs
from three places:

- Its hooks.
- The callables it gives the game, such as menu entries, view entries, sound listeners, and
  race kinds.
- Anything that it sets up itself, such as a signal or a timer.

## Hooks

`PluginHost.HOOKS` declares each hook with a kind and its arguments. [hooks.md](hooks.md) lists every
hook.

### Hook kinds

| Kind | How the game runs it |
|---|---|
| AWAIT | The game awaits each callable in turn. `menus_ready` is the only AWAIT hook. |
| CALL | The game calls each callable and never awaits it. CALL hooks can run every frame or every tick, so a callable must return at once. |
| FILTER | The game passes a value through each callable in turn ([Filters](#filters)). |

### Filters

A FILTER callable gets the value first, then the hook's other arguments. It returns the value,
changed or as it was. The game treats the result as follows:

| Result | What the game does |
|---|---|
| The value's type | Passes it to the next callable |
| An int for a float, or a float for an int | Converts it back to the type that went in |
| Nothing, or another type | Passes over the callable, and warns once |
| False, from a bool filter that got true | Ends the chain. The result is false. |

For `car_data`, the game passes over a null result without a warning, and it warns about another
type on every call.

### Joining a hook

A method named `_<hook>` joins that hook at order 0. `add_hook` joins any callable at any order. It
can also move a `_<hook>` method to another order:

```gdscript
func _race_frame(frame: Dictionary) -> void:   # joins race_frame at order 0
	pass

func _plugin_loaded() -> void:
	add_hook("race_frame", _race_frame, -10)    # joins it at order -10 instead
	add_hook("race_end", func(about: Dictionary) -> void: log_info("ended"), 5)
```

Lower orders run first. Callables with the same order run in the order they joined. The `_<hook>`
methods of different plugins join in load order.

`add_hook` returns false, with a warning, in these cases:

- No hook has the name. The warning suggests the nearest name.
- The callable has joined the hook already.
- The hook is a race hook and a race is on ([Race hooks](#race-hooks)).

`remove_hook(hook_name, fn)` takes a callable out. It returns false when the callable had not joined
the hook, and for a race hook during a race.

A hook that is running goes on with the list of callables it started with.

### Race hooks

The race hooks are `sim_event` and the hooks that [hooks.md](hooks.md) marks **sim**. They change
only outside a race. A race takes their callables when the game makes it, so joining or leaving one
changes the next race ([simulation.md](simulation.md)).

## What switch-off removes

The entry object records everything that the plugin makes through it. Switch-off removes all of
it:

| Area | What the plugin made |
|---|---|
| Entry object | Hooks and services |
| `game_files` | Game file layers |
| `settings` | Options added from code |
| `views` | View entries, models, cameras, passes, pictures, overlays, and scene nodes |
| `sound` | Sound cards, listeners, and playing sounds |
| `input` | Actions, tick values, routes, controller lights, and rumble |
| `race` | Routine wraps, kinds, state objects, the opponent driver, and track pieces |
| Menus object | Menu entries, screens, and main menu buttons |

Switch-off also gives back each place that the plugin held, such as the race container or the
shading. Plugins can be switched off in any order.

Two things stay: the plugin's data folder and its saved settings.

The game does not track what the plugin makes outside the API, such as a signal it connects or a
timer it starts. Undo those in `_plugin_unloading()`. Add nodes only with `views.add_overlay` and
`views.add_node`, which free the nodes with their view.

A plugin can build a screen on another plugin's screen, through the `below` argument of the
`set_screen` maker. The new screen then holds the other plugin's code. List the other plugin in
`depends`, so that the game switches your plugin off first.

## Switching on and off live

The Plugins page switches a plugin at once. It saves the switch in `settings.cfg`, so the next
launch loads the same plugins.

### Switching on

1. Before the first plugin from outside the game switches on, the page shows the outside-plugin
   warning ([index.md](index.md#plugins-from-outside-the-game)). If the player backs out, the plugin
   stays off.
2. The game reads `plugin.cfg` again, and checks the new values. A changed `id` is a problem until
   the next launch.
3. It switches the plugin on as at launch, with a new entry object, its data layers,
   `_plugin_loaded`, and the `_<hook>` joins. It also switches on each plugin that is on and was waiting for this one
   as a dependency.
4. It runs the plugin's `menus_ready` callable with the menus that are there already.
5. If the plugin brings the sound card that the settings name, the game switches to that card.
6. If the plugin joined `menu_song`, or has a game file layer with the playing menu song's `.KMS`
   file, the menu song starts again.

A plugin switched on live comes last in load order. Its hooks run after the other plugins' hooks of
the same order.

### Switching off

First, the plugins that depend on this one switch off, the last loaded first. They switch on again
with this plugin.

For each plugin, the game does this:

1. It runs `_plugin_unloading()`, while the groups still work. Save there.
2. It removes everything that the entry object recorded ([above](#what-switch-off-removes)):
   - The view entries are rebuilt from the game's own, with the other plugins' layers.
   - If the plugin's sound card was on, the game's own card comes back.
   - With the plugin's game file layers, its cars go too.
3. It lets the entry object go. It also forgets what this launch gave the plugin: its failure,
   whether it became a race plugin, its pieces, and the options its code added.

### Code left running

Plugin code can still run after switch-off, for example from a timer or a signal left behind. Its
calls are switched off. Each call does nothing, warns, and returns its failure value. `own_id` and
the three log calls keep working.

### Edited files

| File | When the game reads it again |
|---|---|
| `plugin.cfg` | Each time the plugin switches on |
| Scripts | At the next launch only. The script stays in Godot's cache. |

Static variables keep their values when the plugin switches on again, so reset them in
`_plugin_loaded`. An archive stays mounted.

### Plugins that change races

A plugin becomes a **race plugin** in any of these ways:

- It declares the `sim` layer.
- It makes a `race` call other than `add_piece`.
- It joins a race hook.
- Its `car_data` filter changes a car.
- One of its game file layers changes the race data of a car, a driver, or `GAME.PRE`.

A plugin becomes a **track plugin** when it declares the `track` layer or adds a track piece.

Both kinds change races:

- Replays record them.
- Their options are race options, unless an option says otherwise ([options.md](options.md)).
- They switch on and off only outside a race. During a race, the Plugins page greys them with
  "switches only outside a race".

A race plugin's times go in the track's `.HIX`, never its `.HIG`. The high score table shows the
seven fastest times of both files, plugin times in another colour. Once a `race_input` filter
changes the input, races count as plugin races until every plugin that joined `race_input` is
switched off.

A replay can name race or track plugins other than the ones running. When each plugin that the
replay names is there at its recorded version, the game offers to switch the plugins. It saves the switch in
`settings.cfg`, as the Plugins page does. When the replay switches on a plugin from outside the
game, the game shows the outside-plugin warning first. Load REPLAY on the Replay Menu leaves the
race first, and then the main menu loads the replay.

## Failing

A plugin that cannot work calls `fail(why)`:

```gdscript
var _horn: AudioStream


func _plugin_loaded() -> void:
	_horn = files.load_sound("horn.wav")
	if _horn == null:
		fail("no horn.wav")
		return
```

`fail` removes what switch-off removes, with two exceptions. It does not run `_plugin_unloading`,
and options that the plugin added from code stay on its settings screen until switch-off. The
Plugins page shows "failed" and the reason.

When a race or track plugin fails during a race, these rules apply:

- Its race code keeps running until the race ends.
- From the failure on, its actions read as not held and its tick values read 0.
- It still counts as a race plugin, so its times go in the `.HIX`.
- Replays record its version with " failed" after it.

## Unavailable on this device

A plugin may not suit the device. For example, the screen may be too narrow for it, or the GPU may
lack something that it needs. The plugin tests the device with a script that `device_check` in
`plugin.cfg` names. The game runs it once at launch, whether the plugin is on or off. A plugin from
outside the game runs it only after the player has agreed to outside plugins.

The script extends `RefCounted`. Its `_init` gets `done`, which it calls once, then or later, with
`""` when the device suits the plugin, or with why it does not:

```gdscript
extends RefCounted

func _init(done: Callable) -> void:
	done.call("no screen" if DisplayServer.get_screen_count() == 0 else "")
```

The game keeps the object until it calls `done`. The script gets no entry object, so it uses Godot
alone. A check that is missing, does not compile or start, or answers with no String counts as a
no, and the log warns. A loaded plugin that finds out later calls `unavailable(why)` instead.

A plugin that is off only leaves the Plugins page. A loaded plugin loses what `fail` removes, with
the same rules during a race. Other code treats the plugin as failed: `has_plugin` returns false,
the plugins that depend on it do not load, and replays record its version with " failed".

These things differ from `fail`:

- The log gets an info line instead of a warning: `[<id>] unavailable on this device: <why>.`
- The Plugins page leaves the plugin out, and so its settings screen too. With no plugin left to
  list, the Options menu loses its Plugins button.
- A plugin that depends on it gives the reason "needs plugin <id>, which this device can't run".
- The plugin stays out until the next launch. It does not load again in this launch, even when a
  plugin that it depends on switches off and on again.
- Its On or Off in `settings.cfg` stays. The device is tested again at each launch.

Use `fail` for a real error, so that the player and the plugin's author see it on the Plugins page.

## Notifications about races

`race_start`, `race_restart`, `race_resume`, `race_end`, and `replay_start` are CALL hooks. Nothing
they do changes the race. A plugin that must change the race is a race plugin
([simulation.md](simulation.md)).

| Hook | When it runs |
|---|---|
| `race_start` | A race from the menus is set up, before its first tick. |
| `race_restart` | The player picks Re-Start Driving on the Replay Menu. |
| `race_resume` | The player picks Continue Driving on the Replay Menu. |
| `race_end` | The drive or the idle demo is over. It runs once after each `race_start`, `race_restart`, or `race_resume`, and once after the idle demo. Other replays have no `race_end`. |
| `replay_start` | A replay is set up by Load Replay, View Replay, or the idle demo. |

Each hook gets a read-only dictionary with these keys:

| Key | Value |
|---|---|
| `track` | The track's name |
| `track_file` | The track's file. `""` for a replay or a track from the editor. |
| `car` | The player's car id |
| `opponent` | The opponent's driver, 1 to 6. 0 for no opponent. |
| `opponent_car` | The opponent's car id. `""` without an opponent. |
| `replay` | True for a replay, the idle demo included |
| `demo` | True for the idle demo |
| `ticks` | The race's tick. Only `race_resume` and `race_end` have this key. |
| `end_kind` | How the race ended ([End kinds](#end-kinds)). Only `race_end` has this key. |
| `finished` | True when the race ended at the finish. Only `race_end` has this key. |

### End kinds

| `end_kind` | The race ended by |
|---|---|
| 0 | Nothing |
| 1 | A crash |
| 2 | Driving into water |
| 3 | The finish |
| 4 | Esc, the time limit, or a full replay buffer |
