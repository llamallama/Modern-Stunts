Covers: game/modding/api/menus_api.gd, game/menu/menus.gd (screens, screen_layers, main_buttons, main_picture, main_areas, config, entry_run), game/menu/options_menu.gd, game/menu/extras_menu.gd, game/menu/controls_menu.gd (entries, edit), game/menu/replay_panel.gd (display entries), game/menu/eval_screen.gd (evaluation filter), game/menu/opponent_menu.gd (entry_picture), game/menu/plugins_page.gd

# Menus and screens

The menus are the original's screens, ported. Your plugin changes them through the menus object
(`MenusApi`) that the `_menus_ready(menus)` hook passes. You may keep that object and call it later.

Everything the object adds is your plugin's. Switching the plugin off takes out its entries, screens
and buttons, and gives back the main menu's picture and areas.

Screens draw in the original's 320x200 pixels and palette. Use `show_message` and `ask` for boxes in
the original's look, and `files.load_sprite` for a picture in the game's palette.

`docs/plugin_examples/menus/` adds an Extras entry that asks a question and shows a message.

## Messages and questions

Both calls work only while the menus show. Await them.

```gdscript
## Shows `text` in the message box; await it. False outside the menus.
func show_message(text: String) -> bool

## Shows `title` and `choices` ("" a gap); greyed, initial and the result are
## indexes into choices. -1 outside menus, and on backing out (no warning).
func ask(title: String, choices: PackedStringArray, greyed := PackedInt32Array(), initial := 0) -> int
```

A `"\n"` in the text starts a new line. The game drops the characters `[`, `]`, `}` and `@`, which
the original's box reads as layout.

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

Without `before_id`, or with an id that is not on that menu, the entry goes at the end. Every menu
reads these spec keys:

| Key | Value |
|---|---|
| `label` | A String, or a `Callable() -> String` that the menu calls each time it draws. |
| `greyed` | Optional: a bool, or a `Callable() -> bool`. |
| `run` | `func(menu) -> Variant`, awaited when the player picks the entry. An entry without `run` is greyed. |

Labels lose the original's layout characters and are cut to fit. The ids `plugins` and `extras` are
the game's own, and so are the keys `core` and `mop`, which `add_entry` drops from a spec.

`run` runs as your plugin's code, so what it adds is your plugin's. It reads the race setup with
`menus.race_setup()`:

```gdscript
## A copy of the race setup: car, paint, transmission, opponent, opp_car,
## opp_paint, opp_transmission, human_opponent, track.
func race_setup() -> Dictionary
```

### Options and Extras

On `"options"` and `"extras"`, `run` gets the `OptionsMenu` or `ExtrasMenu`. A `run` that returns
null shows that menu again. Any other value goes back to the main menu, which plays it as a
`ReplayFile`.

```gdscript
func _menus_ready(menus: MenusApi) -> void:
	menus.add_entry("options", "sample.hello", {"label": "Sample",
		"run": func(_menu: Object) -> Variant:
			await menus.show_message("Hello from a plugin.")
			return null}, "done")
```

The Options menu shows at most 2 plugin entries. The rest become the first
entries of the Extras menu. The Extras menu lists those, then the `"extras"` entries, ten to a page,
and the Options menu shows an **Extras** button while that list has an entry. The main menu's
buttons are areas of a fixed picture, so the Extras menu is where a plugin's own screens usually go.

The game's own Options entries are `controls`, `graphics`, `music`, `sound`, `card`, `replay`, `dos`
and `done`; use them as `before_id`. **Plugins**, **Exit to DOS** and **Done** always come last, in
that order.

### Controls

On `"controls"`, `run` gets the `ControlsMenu`. An entry shows on the main Controls page after
**Lights** and **Rumble**. With the spec key `seat` (from 0), it shows on that seat's bindings page
instead, after the groups.

The game's own `player_1` entry, the player's keys and buttons, starts the main page's list. Put
settings before it and binding pages after it. `menu.edit(source)` shows a `BindingSource`'s pages
([input.md](input.md#a-controls-page-of-your-own)).

```gdscript
# game/plugins/analog_controls/main.gd, shortened: a dead zone on one seat's page
menus.add_entry("controls", "analog_controls." + option, {"seat": seat,
	"label": func() -> String: return "%s dead zone: %d%%" % [what, dead_zone(option)],
	"greyed": func() -> bool: return not settings.value(part),
	"run": func(_menu: ControlsMenu) -> Variant:
		settings.set_value(option, next_zone(option))
		return null})
```

### In-race Display Options

On `"display"`, the entry is a button after the in-race Display Options dialog's own, and `run` gets
the `ReplayPanel`. The game awaits `run` once the dialog has closed, then draws the race again. With
the spec key `stay` true, the dialog opens again on that entry and reads the labels and greying
anew. `game/plugins/wide_dash/` cycles its settings this way:

```gdscript
menus.add_entry("display", "wide_dash.method", {"label": func() -> String: return "Sides: %s" % settings.value("method"),
	"stay": true, "run": func(_menu: Object) -> void: _cycle("method")})
```

## Screens

Each screen has a name. The main menu, the Options menu and the race open screens by name, so you can
replace or wrap one screen and leave the rest:

```gdscript
## Screen `screen_name` made by `make`(below); Callable() takes it out. False
## for an unknown screen.
func set_screen(screen_name: String, make: Callable) -> bool
```

`make` gets `below`, a Callable that makes the screen under yours: the game's, or another plugin's.
It returns an object with a coroutine `run(config: Dictionary)`. Screens stack across plugins: the
latest plugin's shows, and taking it out shows the one below. A second call from your plugin
replaces its own.

```gdscript
# MyTrackMenu is the plugin's own class with run(config)
menus.set_screen("track", func(below: Callable) -> Object: return MyTrackMenu.new(below))
```

A replacement keeps the screen's `run` signature and return value:

| Name | Screen | `run` returns |
|---|---|---|
| `car`, `opponent`, `opponent_car`, `track`, `options` | The main menu's screens | A `ReplayFile` to play, anything else for the main menu. `track` is `run(config, entry := 0)`, and entry 1 opens the editor first. |
| `replay` | The replay panel after Esc in a race | `"continue"`, `"restart"` or `"main_menu"` |
| `evaluation` | After a race | 1 to drive again, else the main menu |
| `track_editor` | New/Edit Tracks | Nothing. It leaves the track in `config["track_data"]`. |
| `intro` | The 3D intro and credits | 1 after a key. The game calls the object's `free_nodes()`, when it has one, once the intro's last picture is gone. |
| `controls`, `graphics`, `plugins`, `extras`, `plugin_settings` | Options menu pages, not in the original | Nothing |

`config` is the game's configuration as plain data, which screens read and write without knowing
each other. Its keys are `car`, `paint`, `transmission`, `opponent`, `human_opponent`, `opp_car`,
`opp_paint`, `opp_transmission`, `track`, `track_dir`, `track_file`, `music`, `sound_effects`,
`replay_dir` and `replay_name`.

The game makes and runs a screen as the code of the plugin whose layer is on top. So what the screen
adds belongs to that plugin and goes with it.

## The main menu

The main menu has the original's five buttons: **Drive**, then the car, opponent, track and options
screens. A plugin can draw the menu, move the buttons' click areas, and add buttons.

```gdscript
## The main menu drawn by `make`() -> StuntsSprite; Callable() lets go. False
## while another plugin has it.
func set_main_picture(make: Callable) -> bool

## The click areas of the original's five buttons; [] lets go. False while
## another plugin has them.
func set_main_areas(areas: Array[Dictionary]) -> bool

## Main menu button `button_id` with hit area `area`, opening the screen
## that `make`() gives. False for an empty or taken id.
func add_main_button(button_id: String, make: Callable, area: Dictionary) -> bool
```

`make` for the picture draws the whole menu, buttons and all, for example from `files.load_sprite`.

An area has `x1`, `x2`, `y1` and `y2`, inclusive, in 320x200 pixels, and `left` and `right`: the
indexes of the areas that Left and Right go to. The five buttons are areas 0 to 4. Plugin buttons
follow, in the order they were added. A missing key reads 0, and a missing `left` or `right` keeps
the cursor where it is. `set_main_areas` takes up to five areas; a missing one keeps the original's.

A button's `make` makes its screen, an object with `run(config)` as above. Its id is also a screen
name, so other plugins can wrap it with `set_screen`. To reach a new button with the arrow keys,
give the original's areas new `left` and `right` values with `set_main_areas`.

## The car menu

```gdscript
## The car that the car menu shows for car `car` (0 the player's, 1 the
## opponent's): {car_id, paint}; empty while none shows (no warning).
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
	# ... [y, text] pairs built with about["text"].call("elt"), about["fps"] ...
	shown["lines"] = lines
	shown["outcome"] = outcome
	shown["driver"] = false
	shown["table"] = false
	return shown
```

`shown` has these keys:

- `lines`: `[[y, text], ...]`, each line drawn outlined and centred at row y in place of the
  original's statistics. It is empty for the original's.
- `outcome`: 0 when the player won, 1 when the opponent won, 2 for neither. It is read only when
  `lines` has lines.
- `driver`: false hides the opponent's animation and words.
- `table`: false hides the high score table.

A key left out of the result keeps its value.

`about` is read-only. It has `stats` (`RaceState.stats`), `fps`, `opponent`, `human_opponent` (true
when a second player drove the opponent's car) and `text`. `text` is a Callable that gives a
MISC.PRE text by id, such as `"elt"`, `"top"` or `"mph"`.

A filter that builds its own lines can use the screen's rules:

- `EvalScreen.outcome_of(total, field_144)` gives `outcome` for the player's finish `total` and the
  opponent's `field_144`, each 0 for none.
- `EvalScreen.time_texts(t, fps, finish, penalty, suffix := "")` gives the lines of the time (or its
  dnf) and the penalty. `t` is the `text` Callable.
- `EvalScreen.stat_texts(t, end_frame, stats)` gives the lines of average speed, impact, top speed
  and jumps. `stats` has `trav_dist`, `impact_speed`, `top_speed` and `jump_count`, and `end_frame`
  is the frame at which the car finished.

## The opponent menu's own entry

A plugin that drives the opponent's car with `race.set_opponent_driver`
([simulation.md](simulation.md)) gets a seventh entry on the opponent menu, after the six
drivers. Its `entry_spec` keys are on that page. The menu shows the entry's `text`, with `]` between
lines, and the picture of its `stand_in` driver.

An optional `picture` key draws the entry's picture instead of the stand-in's:

```gdscript
func _picture(wnd: Bitmap8, sdosel: ResFile, palette: PackedColorArray, at: Vector2i) -> void
```

With `at.x` below 0, draw where a driver's picture stands on the opponent menu. Otherwise, draw with
the picture's top left at `at`, as the car menu asks. `OpponentMenu.entry_picture` calls it.
