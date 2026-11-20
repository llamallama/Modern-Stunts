Covers: game/modding/stunts_plugin.gd (get_option, set_option, declare_option), game/modding/plugin_info.gd (options, affects_race, fit_value), game/modding/plugin_host.gd (race options), game/menu/plugin_settings.gd, docs/formats.md (.RPX, .TRX)

# Options

A plugin's settings are options: declared in `plugin.cfg`'s `[options]` or from code, shown on the
plugin's settings screen, and kept in `user://settings.cfg` under `[plugin.<id>]`.

## Declaring

In `plugin.cfg` (types and keys on [plugin-cfg.md](plugin-cfg.md#options)):

```ini
[options]
grip={"type": "int", "label": "Grip %", "min": 30, "max": 100, "step": 10, "default": 70}
spray={"type": "bool", "label": "Spray", "default": true}
look={"type": "choice", "label": "Puddles", "choices": ["Dark", "Light"], "default": "Dark", "race": false}
```

From code, while the plugin is loaded:

```gdscript
declare_option("laps", {"type": "int", "label": "Laps", "min": 1, "max": 9, "default": 3})
```

`declare_option` returns false, with a warning, for a spec it cannot use; a key declared again is
replaced. A plugin that is off runs no code, so its settings screen then shows only the
`plugin.cfg` options; prefer `plugin.cfg` unless the options depend on what the plugin finds at load.
Options declared from code are forgotten when the plugin is switched off.

## The settings screen

A plugin with options gets Switch, Settings and Back on the Plugins page. Settings lists each option
as "label: value": a bool switches On / Off, a choice goes to the next choice (round to the first),
an int opens Lower / Higher by its step within min and max. Each pick saves the value at once and then
runs the `option_changed` hook (CALL) with the plugin's id, the key and the new value. The hook goes to
every plugin, so check the id:

```gdscript
func _option_changed(plugin_id: String, key: String, value: Variant) -> void:
	if plugin_id == info.id:
		log_info("%s is now %s" % [key, value])
```

## Reading and writing

```gdscript
var n := int(get_option("times"))          # the saved value, else the declared default
var x = get_option("not_declared", 5)      # the saved value, else 5
set_option("starts", int(get_option("starts", 0)) + 1)
```

`get_option(key)` without a default gives the declared one. Values are stored as Godot Variants, so
read them with the type you expect (`int(...)`, `bool(...)`, `str(...)`). `set_option` saves at once;
it does not run `option_changed`. Any key can be stored this way, declared or not; only declared ones
show on the settings screen. Arrays and Dictionaries come back as copies: change one, then set it
again.

Options are cheap to read: reading one each frame or tick is fine.

## Race options

An option that changes the race must give the same value whenever that race is played, or a replay
would play differently from the drive. These are race options:

- an option with `"race": true`;
- without `race`, every option of a plugin that counts for replays: layers `sim` or `track`, a sim
  reason (any sim registration, see [simulation.md](simulation.md)), or track pieces.

`"race": false` opts an option out: a look, a dead zone, a controller choice. Declare it so whenever
the race does not read the option.

What the game does with race options:

- **Recorded.** A replay made with sim or track plugins gets a `.RPX` sidecar beside the `.RPL`, with
  an `[options.<id>]` section holding each race option's value at the race's start
  (`PluginHost.race_option_values`). A track saved in the editor with plugin pieces gets a `.TRX`
  sidecar with the values of its pieces' plugins' race options (the settings' values when the editor
  saved the track). Formats: [docs/formats.md](../formats.md).
- **Stood in for the settings.** While a race runs, `get_option` gives the race's value, not the
  settings': a replay's recorded value while it plays, a `.TRX`'s on a track with plugin pieces, else
  the settings' value as it was at the race's start (`PluginHost.use_race_options`). So a `set_option`
  during a race changes the next race, and Restart plays the same as the drive. The settings are never
  changed by this.
- **Fitted.** A race option's value is always one the option takes: an int clamped to its range,
  anything else invalid replaced by the default (`PluginInfo.fit_value`).
- **Checked.** A replay or track is refused, with the reasons in a dialog, when its recorded values
  do not fit the plugins running: values for a plugin it does not name, an option that is not there or
  is not a race option, a value the option does not take, a race option of a named plugin without a
  value, or values for a plugin that no longer changes races (for example one that took its routine
  off since, see `unjoin_routine`), which asks the player to "Set <label> to <value>"
  (`PluginHost.race_option_problem`).

Read race options in the sim (`sim_reset`, a routine, a sim hook) and keep what the race needs in
plugin race state ([simulation.md](simulation.md#plugin-race-state)), as
`docs/plugin_examples/wet_road/` does:

```gdscript
func _sim_reset(race: Race) -> void:
	@warning_ignore("integer_division")
	vars.grip = int(get_option("grip")) * 256 / 100
	vars.spray = bool(get_option("spray"))
```

## An option that switches the race's changes off

A plugin whose race changes depend on an option (a routine wrapped only when it is on) can take its
layer off with `unjoin_routine(routine, fn)` outside a race. With no layer, kind, state or sim hook of
it left, and its sim reason a routine's, it stops being a sim plugin: its races enter the high score
tables again and its replays need no sidecar.
