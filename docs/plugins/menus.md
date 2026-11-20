Covers: game/menu/menus.gd (screens, menu_buttons, options_buttons, extras, controls, display_options, main_picture, main_areas, add_*), game/modding/menu_changes.gd, game/menu/eval_screen.gd (evaluation filter), game/menu/opponent_menu.gd (entry_picture), game/menu/extras_menu.gd, game/menu/plugins_page.gd

# Menus and screens

The menus are the original's screens, ported, run by a `Menus` object. A plugin gets it in
`_menus_ready(menus)` (also `host.menus` once it exists) and changes its tables directly. The host
records each change as the plugin's and puts it back when the plugin is switched off
([lifecycle.md](lifecycle.md#menu-table-changes)), so change the tables in `_menus_ready` or in a hook
callable, not from a timer or a signal.

Screens draw in the original's 320x200 pixels and palette: `Dialog.show` for boxes in the original's
look, `MenuScreen` (`menu.screen`) for drawing, `StuntsPlugin.load_sprite` for a picture of a file in
the game's palette.

## Options menu buttons

`Menus.options_buttons` lists the Options menu's buttons in order. A plugin's button:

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

`add_option(entry, before)` inserts it before the button with id `before` (at the end without one).
`run` is awaited; returning null shows the Options menu again, anything else is what the Options menu
returns (a `ReplayFile` is played). An entry without a `run` Callable is greyed. Labels lose dialog
control characters and are cut to fit. The menu shows at most `Menus.OPTIONS_CAP` (2) plugin buttons;
the rest become the first entries of the Extras menu, and the game adds the Extras button when there
are any. The game's own buttons (`controls`, `graphics`, `music`, `sound`, `card`, `replay`, `dos`,
`done`, and `plugins`) are entries too and can be moved, but leave their keys alone.

## Extras menu

`Menus.extras` holds entries for the Extras menu, which the Options menu shows (before Plugins) when
any plugin added one. The main menu's buttons are areas of a fixed picture, so this is where a
plugin's own screens are usually reached:

```gdscript
menus.add_extra({
	"id": "menus_data.greet",
	"label": "Example greeting",
	"run": func(menu: ExtrasMenu, _config: Dictionary) -> Variant:
		await Dialog.show(menu.screen, 1, true, "Hello!]", -1, -1, Dialog.BORDER_COLOUR)
		return null,
})
```

The keys and `run`'s return are those of an Options button. (`docs/plugin_examples/menus_data/`.)

## Controls page entries

`Menus.controls` holds the Controls page's entries after Rumble and Lights: `id`, `label`,
`greyed`, `run(menu: ControlsMenu, config)`, and an optional `player` (1 or 2) that puts the entry on
that player's bindings page instead, after the groups. The game's own `player_1` entry (the player's
keys and buttons) is there from the start: insert settings before it and binding pages after it.
`menu.edit(source)` shows a `BindingSource`'s pages ([input.md](input.md#players-and-binding-pages)).

```gdscript
# game/plugins/analog_steering/main.gd: each player's dead zone on their own page
for player in [1, 2]:
	var option := DEAD_ZONE if player == 1 else DEAD_ZONE2
	menus.add_control({"id": "analog_steering." + option, "player": player,
		"label": func() -> String: return "Stick dead zone: %d%%" % dead_zone(option),
		"run": func(_menu: ControlsMenu, _config: Dictionary) -> Variant:
			set_option(option, (dead_zone(option) + 5) % 55)
			return null})
```

## In-race Display Options

`Menus.display_options` adds buttons after the in-race Display Options dialog's own (the replay
panel's). Keys: `id`, `label`, `greyed`, `run(panel: ReplayPanel, config)` and `stay` (bool). `run` is
awaited once the dialog has closed, then the race is drawn again; with `stay` the dialog opens again
on that entry, labels and greying read anew. `game/plugins/wide_dash/` cycles its options this way:

```gdscript
menus.add_display_option({"id": "wide_dash.method", "label": func() -> String: return "Sides: %s" % get_option("method"),
	"stay": true, "run": func(_panel: ReplayPanel, _config: Dictionary) -> void: _cycle("method")})
```

## Screens

`Menus.screens` maps a screen id to a Callable that makes an object with a coroutine
`run(config: Dictionary)`. The main menu, the Options menu and the race open screens by id
(`menus.open(id, config)`), so a plugin can replace or wrap one without touching the rest:

```gdscript
# an illustration: MyTrackMenu is the plugin's own class with run(config)
var original: Callable = menus.screens["track"]
menus.screens["track"] = func() -> Object: return MyTrackMenu.new(menus, original)
```

A replacement keeps the entry's signature and return value. The ids and their returns:

| Id | Screen | `run` returns |
|---|---|---|
| `car`, `opponent`, `opponent_car`, `track`, `options` | The main menu's screens | A `ReplayFile` to play, anything else for the main menu (`track`'s `run(config, entry := 0)`: entry 1 opens the editor first) |
| `replay` | The replay panel after Esc in a race | `"continue"`, `"restart"` or `"main_menu"` |
| `evaluation` | After a race | 1 to drive again, else the main menu |
| `track_editor` | New/Edit Tracks | Leaves the track in `config["track_data"]` |
| `intro` | The 3D intro and credits | 1 after a key; `free_nodes()`, when the object has it, is called once the intro's last picture is gone |
| `controls`, `graphics`, `plugins`, `extras`, `plugin_settings` | Options menu pages (not in the original) | |

`menus.config` is the game's configuration as plain data (`car`, `paint`, `transmission`, `opponent`,
`human_opponent`, `opp_car`, `opp_paint`, `track`, `music`, `sound_effects` ...), which screens read
and write without knowing each other.

A screen that wraps another plugin's screen captures that plugin's callable; list that plugin in
`depends`.

## The main menu

`Menus.menu_buttons` lists the screen id of each main menu button in the original's order
(`["", "car", "opponent", "track", "options"]`; the first is Drive). `Menus.main_picture` is null for
the original's picture, or a `Callable() -> StuntsSprite` drawing a plugin's own (from `load_sprite`),
buttons and all. `Menus.main_areas` holds one hit area per button: `x1`, `x2`, `y1`, `y2` (inclusive,
in 320x200 pixels) and `left` / `right` (the area Left and Right go to). A plugin with its own picture
may move the areas, or add one with its screen id appended to `menu_buttons` and its neighbours'
`left` / `right` changed to reach it.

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

`shown` has `lines` (`[[y, text], ...]`, each drawn outlined and centred at row y in place of the
original's statistics; empty for the original's), `outcome` (0 the player won, 1 the opponent, 2
neither; used with `lines`), `driver` (false: no opponent animation or words) and `table` (false: no
high score table). `about` is read-only: `stats` (`RaceState.stats`), `fps`, `opponent`, `race` (the
`Race`) and `text` (a Callable giving a MISC.PRE text by id, such as `"elt"`, `"top"`, `"mph"`). A
key left out of the result keeps its value. `game/plugins/split_screen/` uses it for two players'
statistics.

## The opponent menu's own entry

A plugin that drives the opponent's car (`drive_opponent`, [simulation.md](simulation.md#the-opponent-driver))
gets a seventh entry after the six drivers on the opponent menu. Its entry Dictionary gives `label`,
`text` (the description, `]` between lines) and `stand_in` (the driver whose picture and number stand
in for it). An optional `picture` key, `Callable(wnd: Bitmap8, sdosel: ResFile, palette: PackedColorArray, at: Vector2i)`,
draws the entry's picture instead of the stand-in's, where a driver's picture stands (`at.x < 0`) or
with its top left at `at` (the car menu) (`OpponentMenu.entry_picture`).
