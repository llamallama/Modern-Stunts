Covers: game/menu/menus.gd (screens, menu_buttons, options_buttons, extras, controls, display_options, main_picture, main_areas, add_*), game/menu/dialog.gd, game/menu/options_menu.gd, game/menu/extras_menu.gd, game/menu/controls_menu.gd, game/menu/replay_panel.gd (display options), game/modding/menu_changes.gd, game/menu/eval_screen.gd (evaluation filter), game/menu/opponent_menu.gd (entry_picture), game/menu/plugins_page.gd

# Menus and screens

The menus are the original's screens, ported and run by one `Menus` object. Your plugin gets it in
`_menus_ready(menus)`, and as `host.menus` once the menus exist. You change its tables directly.

The host records each change as your plugin's and undoes it when the plugin is switched off
([lifecycle.md](lifecycle.md#menu-table-changes)). It sees only changes made in `_menus_ready` or in
a hook callable. A change made from a timer or a signal belongs to no plugin and stays.

Screens draw in the original's 320x200 pixels and palette. Use `Dialog.show` for a box in the
original's look, `menu.screen` (a `MenuScreen`) to draw, and `load_sprite` for a picture in the
game's palette.

## Dialog boxes

`Dialog.show` draws a framed black box of text, as the original's `show_dialog` does, and returns an
int:

```gdscript
static func show(screen: MenuScreen, kind: int, save: bool, text: String, x: int, y: int, border: int, extra: Array = [], initial: int = 0) -> int
```

`text` is ASCII with these codes:

| Code | Effect |
|---|---|
| `]` | Ends a line. End the last line with it too, or the line is not drawn. |
| `}` | Adds a gap of 4 pixels, or 3 pixels among the buttons. |
| `@` | A field: drawn as a space. Kind 3 gives its position. |
| `[` | Starts a button. The button's label runs to the next `[` or the end. A `]` in it ends its line. |

`kind` sets what the call does:

| Kind | Does | Returns |
|---|---|---|
| 0 | Draws the box. | 0 |
| 1 | Draws the box and waits for a key. | 0 for Esc, else 1 |
| 2 | Draws the box and lets the player pick a button. `extra[i]` other than 0 greys button `i`. `initial` is the button picked first. With exactly two buttons, each label's first letter also picks it. | The button's index, -1 for Esc |
| 3 | Draws the box and writes each field's x and y into `extra`, two entries per field. `extra` must already have that size. | The number of fields |
| 4 | Draws the box and shows it for 40 timer ticks (0.4 seconds). | 1 |

`x` and `y` of -1 centre the box. `border` is the frame's palette colour, usually
`Dialog.BORDER_COLOUR`. With `save` true, kinds 1, 2 and 4 put back the screen under the box before
they return. Kinds 0 and 3 keep it for `Dialog.restore_saved(screen)`.

```gdscript
var pick := await Dialog.show(menu.screen, 2, true, "Reset the counter?]}[Yes][No]", -1, -1, Dialog.BORDER_COLOUR, [], 1)
if pick == 0:
	set_option("count", 0)
```

## Options menu buttons

`Menus.options_buttons` lists the Options menu's buttons in order. `add_option(entry, before)`
inserts an entry before the button whose id is `before`, or at the end without one:

```gdscript
menus.add_option({
	"id": "sample.hello",
	"label": "Sample",                          # or Callable() -> String
	"greyed": false,                            # optional: bool or Callable() -> bool
	"run": func(menu: OptionsMenu, _config: Dictionary) -> Variant:
		await Dialog.show(menu.screen, 1, true, "Hello from a plugin.]", -1, -1, Dialog.BORDER_COLOUR)
		return null,
}, "done")
```

The game awaits `run` when the player picks the button. A `run` that returns null shows the Options
menu again. Any other value is what the Options menu returns to the main menu, which plays a
`ReplayFile`. An entry without a `run` Callable is greyed. Labels lose the dialog codes and are cut
to fit. The keys `core` and `mop` are the game's own, and `add_entry` drops them from a plugin's entry. The ids `plugins` and `extras` are the game's own, and `add_entry` refuses them.

The Options menu shows at most `Menus.OPTIONS_CAP` (2) plugin buttons. The rest become the first
entries of the Extras menu, and the game then adds an **Extras** button.

The game's own buttons are entries too: `controls`, `graphics`, `music`, `sound`, `card`, `replay`,
`dos` and `done`, then `plugins` and `extras` when the game adds them. You can move them, but leave
their keys alone. **Plugins**, **Exit to DOS** and **Done** always come last, in that order, wherever
the table puts them.

## Extras menu

`Menus.extras` holds entries for the Extras menu. The main menu's buttons are areas of a fixed
picture, so the Extras menu is where a plugin's own screens usually go:

```gdscript
menus.add_extra({
	"id": "menus_data.greet",
	"label": "Example greeting",
	"run": func(menu: ExtrasMenu, _config: Dictionary) -> Variant:
		await Dialog.show(menu.screen, 1, true, "Hello!]", -1, -1, Dialog.BORDER_COLOUR)
		return null,
})
```

An entry has the keys of an Options button, and its `run` returns the same. The Extras menu lists the
Options buttons past the cap, then `Menus.extras`, ten to a page. The Options menu shows **Extras**
while that list has an entry. `docs/plugin_examples/menus_data/` adds one.

## Controls page entries

`Menus.controls` holds the Controls page's entries, shown after **Lights** and **Rumble**. An entry
has `id`, `label`, `greyed`, `run(menu: ControlsMenu, config)` and an optional `player` of 1 or 2.
With `player`, the entry is on that player's bindings page instead, after the groups.

The game's own `player_1` entry, the player's keys and buttons, is in the list from the start. Put
settings before it and binding pages after it. `menu.edit(source)` shows a `BindingSource`'s pages
([input.md](input.md)).

```gdscript
# game/plugins/analog_controls/main.gd: a dead zone on one player's page, greyed while its part is off
menus.add_control({"id": "analog_controls." + option, "player": player,
	"label": func() -> String: return "%s dead zone: %d%%" % [what, dead_zone(option)],
	"greyed": func() -> bool: return not get_option(part),
	"run": func(_menu: ControlsMenu, _config: Dictionary) -> Variant:
		set_option(option, (dead_zone(option) + 5) % 55)
		return null})
```

## In-race Display Options

`Menus.display_options` adds buttons after the in-race Display Options dialog's own. An entry has
`id`, `label`, `greyed`, `run(panel: ReplayPanel, config)` and `stay`. The game awaits `run` once the
dialog has closed, then draws the race again. With `stay` true, the dialog opens again on that entry
and reads the labels and greying anew. `game/plugins/wide_dash/` cycles its options this way:

```gdscript
menus.add_display_option({"id": "wide_dash.method", "label": func() -> String: return "Sides: %s" % get_option("method"),
	"stay": true, "run": func(_panel: ReplayPanel, _config: Dictionary) -> void: _cycle("method")})
```

## Screens

`Menus.screens` maps a screen id to a Callable that makes an object with a coroutine
`run(config: Dictionary)`. The main menu, the Options menu and the race open screens by id with
`menus.open(id, config)`, so you can replace or wrap one screen and leave the rest:

```gdscript
# MyTrackMenu is the plugin's own class with run(config)
var original: Callable = menus.screens["track"]
menus.screens["track"] = func() -> Object: return MyTrackMenu.new(menus, original)
```

A replacement keeps the screen's `run` signature and return value:

| Id | Screen | `run` returns |
|---|---|---|
| `car`, `opponent`, `opponent_car`, `track`, `options` | The main menu's screens | A `ReplayFile` to play, anything else for the main menu. `track` is `run(config, entry := 0)`, and entry 1 opens the editor first. |
| `replay` | The replay panel after Esc in a race | `"continue"`, `"restart"` or `"main_menu"` |
| `evaluation` | After a race | 1 to drive again, else the main menu |
| `track_editor` | New/Edit Tracks | Nothing. It leaves the track in `config["track_data"]`. |
| `intro` | The 3D intro and credits | 1 after a key. The game calls the object's `free_nodes()`, when it has one, once the intro's last picture is gone. |
| `controls`, `graphics`, `plugins`, `extras`, `plugin_settings` | Options menu pages, not in the original | Nothing |

`menus.config` is the game's configuration as plain data, which screens read and write without
knowing each other. Its keys are `car`, `paint`, `transmission`, `opponent`, `human_opponent`,
`opp_car`, `opp_paint`, `opp_transmission`, `track`, `track_dir`, `track_file`, `music`,
`sound_effects`, `replay_dir` and `replay_name`.

A screen that wraps another plugin's screen keeps calling that plugin's callable. List that plugin
in `depends`, so it cannot be switched off first.

The game makes and runs a screen as the code of the plugin that put its callable there
(`Menus.with_screen`). So what the screen registers belongs to that plugin and goes with it.

## The main menu

`Menus.menu_buttons` lists the screen id of each main menu button in the original's order,
`["", "car", "opponent", "track", "options"]`. The empty id is **Drive**.

`Menus.main_picture` is null for the original's picture. Set it to a `Callable() -> StuntsSprite` to
draw your own picture, buttons and all, for example from `load_sprite`.

`Menus.main_areas` holds one hit area per button: `x1`, `x2`, `y1` and `y2`, inclusive, in 320x200
pixels, and `left` and `right`, the indexes of the areas that Left and Right go to. With your own
picture you can move the areas. To add a button, append its screen id to `menu_buttons`, append its
area, and change its neighbours' `left` and `right` to reach it.

## The evaluation screen

The `evaluation` FILTER hook changes the statistics shown after a race:

```gdscript
# game/plugins/split_screen/main.gd, shortened
func _evaluation(shown: Dictionary, about: Dictionary) -> Dictionary:
	var race: Race = about["race"]
	if race == null or race.opponent == null or not race.opponent.human or _shown.is_empty():
		return shown
	var lines := []
	# ... [y, text] pairs built with about["text"].call("elt"), about["fps"], about["stats"] ...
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

`about` is read-only. It has `stats` (`RaceState.stats`), `fps`, `opponent`, `race` (the `Race`)
and `text`. `text` is a Callable that gives a MISC.PRE text by id, such as `"elt"`, `"top"` or
`"mph"`. `game/plugins/split_screen/` uses the hook for two players' statistics.

A filter that builds its own lines can use the screen's rules:

- `EvalScreen.outcome_of(total, field_144)` gives `outcome` for the player's finish `total` and the
  opponent's `field_144`, each 0 for none.
- `EvalScreen.time_texts(t, fps, finish, penalty, suffix := "")` gives the lines of the time (or its
  dnf) and the penalty. `t` is the `text` Callable.
- `EvalScreen.stat_texts(t, end_frame, stats)` gives the lines of average speed, impact, top speed
  and jumps. `stats` has `trav_dist`, `impact_speed`, `top_speed` and `jump_count`, and `end_frame`
  is the frame at which the car finished.

## The opponent menu's own entry

A plugin that drives the opponent's car with `drive_opponent`
([simulation.md](simulation.md)) gets a seventh entry on the opponent menu, after the six
drivers. The entry Dictionary's keys are on that page. The menu shows the entry's `text`, with `]`
between lines, and the picture of its `stand_in` driver.

An optional `picture` key draws the entry's picture instead of the stand-in's:

```gdscript
func _picture(wnd: Bitmap8, sdosel: ResFile, palette: PackedColorArray, at: Vector2i) -> void
```

With `at.x` below 0, draw where a driver's picture stands on the opponent menu. Otherwise, draw with
the picture's top left at `at`, as the car menu asks. `OpponentMenu.entry_picture` calls it.
