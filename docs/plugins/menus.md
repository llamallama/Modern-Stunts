Covers: game/modding/api/menus_api.gd, game/menu/menus.gd (screens, screen_layers, main_buttons, main_picture, main_areas, config, entry_run), game/menu/options_menu.gd, game/menu/extras_menu.gd, game/menu/controls_menu.gd (entries, edit), game/menu/replay_panel.gd (display entries), game/menu/eval_screen.gd (evaluation filter), game/menu/opponent_menu.gd (entry_picture), game/menu/plugins_page.gd

# Menus and screens

The menus are the original's screens, ported. Your plugin changes them through the menus object
(`MenusApi`). The `_menus_ready(menus)` hook passes it. You may keep the object and call it later.
[stunts-plugin.md](stunts-plugin.md#menusapi) lists every call.

Everything that the object adds belongs to your plugin. When the player switches the plugin off,
the game takes out its entries, screens, and buttons. The main menu gets back its own picture and areas.

Screens draw in the original's 320x200 pixels and its palette. For a box in the original's look, use
`show_message` and `ask`. For a picture in the game's palette, use `files.load_sprite`.

`docs/plugin_examples/menus/` adds an Extras entry that asks a question and shows a message.

## Messages and questions

Both calls work only while the menus show. Await them.

```gdscript
## Shows `text` in the message box. Await it. False outside the menus.
func show_message(text: String) -> bool

## Shows `title` and `choices` ("" a gap). Greyed, initial, and the result are
## indexes into choices. -1 outside the menus, and on backing out (no warning).
func ask(title: String, choices: PackedStringArray, greyed := PackedInt32Array(), initial := 0) -> int
```

A `"\n"` in the text starts a new line. The game drops the characters `[`, `]`, `}`, and `@`,
because the original's box reads them as layout.

```gdscript
var pick := await menus.ask("Reset the counter?", PackedStringArray(["Yes", "No"]), PackedInt32Array(), 1)
if pick == 0:
	settings.set_value("count", 0)
```

## Menu entries

`add_entry` puts an entry on one of four menus:

```gdscript
## Entry `entry_id` on `menu` ("options", "extras", "controls", "display"),
## before `before_id`. False for another menu, or an empty or taken id.
func add_entry(menu: String, entry_id: String, spec: Dictionary, before_id := "") -> bool
```

The entry goes before the entry `before_id`. Without `before_id`, or when that menu has no such
entry, the entry goes at the end.

### Spec keys

Every menu reads these keys:

| Key | Value |
|---|---|
| `label` | A String, or a `Callable() -> String`. The menu calls it each time it draws. |
| `greyed` | Optional. A bool, or a `Callable() -> bool`. |
| `run` | `func(menu) -> Variant`. The game awaits it when the player picks the entry. An entry without `run` is greyed. |

Some menus read one more key:

| Key | Menu | Value |
|---|---|---|
| `seat` | `"controls"` | The seat, 0 or 1, whose bindings page shows the entry ([Controls](#controls)) |
| `stay` | `"display"` | True opens the dialog again on this entry after `run` ([In-race Display Options](#in-race-display-options)) |

The game takes the original's layout characters out of a label. It cuts the label to fit the box.

### Ids and keys the game keeps

| Kind | Names |
|---|---|
| Entry ids that `add_entry` refuses | `plugins`, `extras` |
| Spec keys that `add_entry` drops | `core`, `mop` |

### What `run` can read

`run` runs as your plugin's code, so what `run` adds belongs to your plugin. It reads the race setup
with `menus.race_setup()`:

```gdscript
## A copy of the race setup: car, paint, transmission, opponent, opp_car,
## opp_paint, opp_transmission, human_opponent, track.
func race_setup() -> Dictionary
```

### Options and Extras

On `"options"`, `run` gets an `OptionsMenu`. On `"extras"`, it gets an `ExtrasMenu`. What `run`
returns decides what comes next:

| `run` returns | Next |
|---|---|
| null | The same menu shows again. |
| A `ReplayFile` | The main menu plays it. |
| Any other value | The main menu shows. |

```gdscript
func _menus_ready(menus: MenusApi) -> void:
	menus.add_entry("options", "sample.hello", {"label": "Sample",
		"run": func(_menu: Object) -> Variant:
			await menus.show_message("Hello from a plugin.")
			return null}, "done")
```

The Options menu shows at most 2 plugin entries. The others move to the Extras menu. There they come
first, and their `run` still gets an `OptionsMenu`. The `"extras"` entries follow, ten to a page.

While the Extras menu has any entry, the Options menu shows an **Extras** button. The main menu's
buttons are areas of a fixed picture, so the Extras menu is the usual place for a plugin's own
screens.

The Options menu's own entries are `controls`, `graphics`, `music`, `sound`, `card`, `replay`,
`dos`, and `done`. Use them as `before_id`. **Plugins**, **Exit to DOS**, and **Done** always
come last, in that order.

### Controls

On `"controls"`, `run` gets the `ControlsMenu`. The entry goes on the main Controls page, after the
list of controllers, **Lights**, and **Rumble**.

When the spec has the key `seat`, the entry goes on that seat's bindings page instead. It goes after
the groups of actions. Seat 0's page is the game's own
`player_1` entry. Seat 1 has a page only when a plugin opens a binding source for seat 1, as
split_screen does. Without one, a seat 1 entry shows nowhere. Any other `seat` puts the entry on
the main page.

The game's own `player_1` entry opens the player's keys and buttons. It starts the main page's list.
Put settings before it and binding pages after it. `menu.edit(source)` shows the pages of a
`BindingSource` ([input.md](input.md#a-controls-page-of-your-own)).

```gdscript
# game/plugins/analog_controls/main.gd, shortened: a dead zone on one seat's page
menus.add_entry("controls", "analog_controls." + option, {"seat": seat,
	"label": func() -> String: return "%s dead zone: %d%%" % [what, dead_zone(option)],
	"greyed": func() -> bool: return not settings.value(part),
	"run": func(_menu: ControlsMenu) -> Variant:
		# ... steps the setting `option` to its next value ...
		return null})
```

### In-race Display Options

On `"display"`, the entry is a button after the buttons of the in-race Display Options dialog.
`run` gets the `ReplayPanel`. The game awaits `run` once the dialog has closed. Then the game draws
the race again. It ignores what `run` returns.

When the spec key `stay` is true, the dialog then opens again on that entry. The dialog reads the
labels and the greying again. `game/plugins/wide_dash/` cycles its settings this way:

```gdscript
menus.add_entry("display", "wide_dash.method", {"label": func() -> String: return "Sides: %s" % settings.value("method"),
	"stay": true, "run": func(_menu: Object) -> void: _cycle("method")})
```

## Screens

Each screen has a name. The main menu, the Options menu, and the race open screens by name. So you
can replace or wrap one screen and leave the others as they are:

```gdscript
## Screen `screen_name` (menus.md) made by `make`(below). Callable() takes it
## out. False for an unknown screen.
func set_screen(screen_name: String, make: Callable) -> bool
```

`make` gets `below`, a Callable that makes the screen under yours. That screen is the game's
screen or another plugin's screen. `make` returns an object with a coroutine
`run(config: Dictionary)`.

Screens stack across plugins. The latest plugin's screen shows. When that screen goes, the screen
below it shows. A second call from your plugin replaces your own screen.

```gdscript
# MyTrackMenu is the plugin's own class with run(config)
menus.set_screen("track", func(below: Callable) -> Object: return MyTrackMenu.new(below))
```

The game makes and runs a screen as the code of the plugin whose screen is on top. So what the
screen adds belongs to that plugin. It goes when that plugin goes.

### Screen names

A replacement keeps the screen's `run` signature and return value:

| Name | Screen | `run` returns |
|---|---|---|
| `car`, `opponent`, `opponent_car`, `options` | The main menu's screens | A `ReplayFile` to play. Anything else goes back to the main menu. |
| `track` | The main menu's track screen. Its `run` is `run(config, entry := 0)`. Entry 1 opens the editor first. | As `car` |
| `replay` | The replay panel after Esc in a race | `"continue"`, `"restart"`, `"main_menu"`, or `"evaluation"`. Anything else goes on with the race. |
| `evaluation` | The screen after a race | 0 to view the replay, 1 to drive again. Anything else goes to the main menu. |
| `track_editor` | New/Edit Tracks | Nothing. It leaves the track in `config["track_data"]`. |
| `intro` | The 3D intro and credits | 1 after a key, else 0. When the object has `free_nodes()`, the game calls it once the intro's last picture is gone. |
| `controls`, `extras` | Options menu pages, not in the original | Null, or what one of their entries' `run` returned |
| `graphics`, `plugins` | Options menu pages, not in the original | Nothing |
| `plugin_settings` | A plugin's settings page, not in the original | Nothing. The game sets the object's `plugin` (a `PluginInfo`) before `run`. |

A plugin's main menu button is a screen too ([The main menu](#the-main-menu)).

### The config

`config` is the game's configuration as plain data. Screens read and write it without knowing each
other. It has these keys:

| Key | Value |
|---|---|
| `car`, `paint`, `transmission` | The player's car |
| `opponent` | The opponent driver, 0 for none |
| `human_opponent` | True when the opponent menu's plugin entry is picked ([The opponent menu's own entry](#the-opponent-menus-own-entry)) |
| `opp_car`, `opp_paint`, `opp_transmission` | The opponent's car. `opp_car` is `""` for none. |
| `track`, `track_dir`, `track_file` | The track. `track_dir` is `""` for the game folder. |
| `music`, `sound_effects` | The sound settings, 1 for on |
| `replay_dir`, `replay_name` | The replay last picked |
| `track_data` | The editor's track, or a loaded replay's. It is there only after one of those. |

## The main menu

The main menu has the original's five buttons: **Drive**, then the car, opponent, track, and options
screens. A plugin can draw the menu, move the buttons' click areas, and add buttons.

```gdscript
## The main menu drawn by `make`() -> StuntsSprite. Callable() lets go. False
## while another plugin has it.
func set_main_picture(make: Callable) -> bool

## The click areas of the original's five buttons (menus.md). [] lets go.
## False while another plugin has them.
func set_main_areas(areas: Array[Dictionary]) -> bool

## Main menu button `button_id` with hit area `area`, opening the screen
## that `make`() gives. False for an empty or taken id.
func add_main_button(button_id: String, make: Callable, area: Dictionary) -> bool
```

### The picture

The picture's `make` draws the whole menu, with its buttons. It can load the picture with
`files.load_sprite`, for example. When `make` returns something other than a `StuntsSprite`, the
original's picture shows.

### Areas

An area is a Dictionary with these keys:

| Key | Value |
|---|---|
| `x1`, `x2`, `y1`, `y2` | The area's corners, inclusive, in 320x200 pixels. A missing key reads 0. |
| `left`, `right` | The index of the area that the Left or Right key goes to. A missing key keeps the cursor where it is. |

The five buttons are areas 0 to 4. Plugin buttons follow, in the order they were added.
`set_main_areas` takes up to five areas. A button without an area in the array keeps the original's
area.

### Buttons

A button's `make` makes its screen, an object with `run(config)` as above. The button's id is also a
screen name, so other plugins can wrap it with `set_screen`. `add_main_button` refuses an id that is
already a screen's name.

To reach a new button with the arrow keys, give the original's areas new `left` and `right` values
with `set_main_areas`.

## The car menu

```gdscript
## The car that the car menu shows for car `car` (0 the player's, 1 the
## opponent's): {car_id, paint}. Empty while none shows (no warning).
func shown_car(car: int) -> Dictionary
```

## The evaluation screen

The `evaluation` filter hook changes the statistics shown after a race:

```gdscript
# game/plugins/split_screen/main.gd, shortened
func _evaluation(shown: Dictionary, about: Dictionary) -> Dictionary:
	if not bool(about["human_opponent"]) or _shown.is_empty():
		return shown
	var stats: Dictionary = about["stats"]
	var outcome := EvalScreen.outcome_of(int(stats.get("total_finish", 0)), int(stats.get("field_144", 0)))
	var lines := []
	# ... [y, text] pairs from EvalScreen.time_texts and stat_texts ...
	shown["lines"] = lines
	shown["outcome"] = outcome
	shown["driver"] = false
	shown["table"] = false
	return shown
```

### The `shown` keys

| Key | Value |
|---|---|
| `lines` | `[[y, text], ...]`. Each line is drawn outlined and centred at row y, in place of the original's statistics. It is empty for the original's. |
| `outcome` | 0 when the player won, 1 when the opponent won, 2 for neither. The game reads it only when `lines` has lines. |
| `driver` | False hides the opponent's animation and words. |
| `table` | False hides the high score table, and the race saves no time. |

A key left out of the result keeps its value.

### The `about` keys

`about` is read-only. It has these keys:

| Key | Value |
|---|---|
| `stats` | A copy of `RaceState.stats` |
| `fps` | The race's ticks per second |
| `opponent` | The opponent driver, 0 for none |
| `human_opponent` | True when a second player drove the opponent's car |
| `text` | A Callable that returns a MISC.PRE text by id, such as `"elt"`, `"top"`, or `"mph"` |

### The screen's helpers

A filter that builds its own lines can use the screen's rules:

| Call | Returns |
|---|---|
| `EvalScreen.outcome_of(total, field_144)` | The `outcome` for the player's finish `total` and the opponent's finish `field_144`. Each is 0 for no finish. |
| `EvalScreen.time_texts(t, fps, finish, penalty, suffix := "")` | The lines of the time, or its dnf, and the penalty. `t` is the `text` Callable. |
| `EvalScreen.stat_texts(t, end_frame, stats)` | The lines of average speed, impact, top speed, and jumps. `stats` has `trav_dist`, `impact_speed`, `top_speed`, and `jump_count`. `end_frame` is the frame at which the car finished. |

## The opponent menu's own entry

A plugin can drive the opponent's car with `race.set_opponent_driver`
([simulation.md](simulation.md#the-opponent-driver)). Then the opponent menu gets a seventh entry,
after the six drivers. Its `entry_spec` keys are on that page.

The menu shows the entry's `text`, in which a `]` ends each line. The menu also shows the picture of
the entry's `stand_in` driver.

An optional `picture` key draws the entry's picture instead of the stand-in's:

```gdscript
func _picture(wnd: Bitmap8, sdosel: ResFile, palette: PackedColorArray, at: Vector2i) -> void
```

| `at` | Where to draw |
|---|---|
| `at.x` below 0 | Where a driver's picture stands on the opponent menu |
| Otherwise | With the picture's top left at `at`. The opponent's car menu passes such an `at`. |

`OpponentMenu.entry_picture` calls the `picture` Callable.
