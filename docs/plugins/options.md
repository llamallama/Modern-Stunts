Covers: game/modding/stunts_plugin.gd (get_option, set_option, declare_option, unjoin_routine), game/modding/plugin_info.gd (options, affects_race, fit_value), game/modding/plugin_host.gd (race options), game/menu/plugin_settings.gd, game/menu/plugins_page.gd, docs/formats.md (.RPX, .TRX)

# Options

A plugin's settings are options. You declare them in the `[options]` section of `plugin.cfg` or from
code. The game shows them on the plugin's settings screen and keeps their values in
`user://settings.cfg`, in the section `[plugin.<id>]`.

## Declaring options

In `plugin.cfg`, each key is an option. [plugin-cfg.md](plugin-cfg.md#options) lists the types and
their keys.

```ini
[options]
grip={"type": "int", "label": "Grip %", "min": 30, "max": 100, "step": 10, "default": 70}
spray={"type": "bool", "label": "Spray", "default": true}
look={"type": "choice", "label": "Puddles", "choices": ["Dark", "Light"], "default": "Dark", "race": false}
```

From code, while the plugin is loaded, call `declare_option`:

```gdscript
declare_option("laps", {"type": "int", "label": "Laps", "min": 1, "max": 9, "default": 3})
```

`declare_option` returns false, with a warning, for a spec it cannot use. Declaring a key again
replaces it. The game forgets options declared from code when the plugin is switched off. A plugin
that is off runs no code, so its settings screen then shows only the `plugin.cfg` options. Use
`plugin.cfg` unless the options depend on what the plugin finds when it loads.

## The settings screen

A plugin with options gets **Switch**, **Settings** and **Back** on the Plugins page. **Settings**
lists each option as `label: value`. Picking an option changes it:

- A bool switches between On and Off.
- A choice goes to the next choice, and from the last back to the first.
- An int opens **Lower**, **Higher** and **Done**, which change it by its `step` within `min` and
  `max`.

The game saves the new value at once. For an int, it saves when that dialog closes. When the value
changed, the game then runs the `option_changed` hook (CALL) with the plugin's id, the key and the
new value. Every plugin gets the hook, so check the id:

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

`get_option(key)` without a default falls back to the declared default. The settings file keeps
Godot Variants, so convert a value to the type you expect with `int()`, `bool()` or `str()`.

`set_option` saves at once. When the value is another than before, it runs `option_changed`, as
the settings screen does. A `set_option` of the same option from inside its own `option_changed`
call saves without running the hook again. `set_option` stores any key, declared or not, but only
declared keys show on the settings screen. Arrays and Dictionaries come back as copies, so
change the copy and set it again.

`get_option` is cheap enough to call each frame or tick.

## Race options

A race option is an option that changes the race. It must have the same value whenever that race is
played, or a replay plays differently from the drive. These options are race options:

- An option with `"race": true`.
- An option without `race`, when its plugin counts for replays. Such a plugin has the `sim` or
  `track` layer, a sim reason ([simulation.md](simulation.md)), or track pieces.

Give `"race": false` to every option that the race does not read, such as a look, a dead zone or a
controller choice.

The game handles race options in four ways:

- **It records them.** A replay made with sim or track plugins gets a `.RPX` sidecar beside the
  `.RPL`. Its `[options.<id>]` sections hold each race option's value at the race's start
  (`PluginHost.race_option_values`). A track that the editor saves with plugin pieces gets a `.TRX`
  sidecar. It holds the race options of its pieces' plugins, with their values when the editor saved
  the track. [docs/formats.md](../formats.md) has both formats.
- **It uses them in place of the settings.** While a race runs, `get_option` gives the race's value.
  For a replay, that is the recorded value. For a track with plugin pieces, it is the `.TRX` value.
  Otherwise it is the setting's value at the race's start (`PluginHost.use_race_options`). So a
  `set_option` during a race changes the next race, and **Restart** plays the same as the drive. The
  settings themselves do not change.
- **It fits them.** `get_option` gives a race option only values that the option takes. It clamps an
  int to its range and replaces any other wrong value with the default (`PluginInfo.fit_value`).
- **It checks them.** The game refuses a replay or a track whose recorded values do not fit the
  running plugins, and shows the reasons in a dialog (`PluginHost.race_option_problem`). The reasons
  are values for a plugin that the file does not name, an option that is missing or is not a race
  option, a value that the option does not take, and a named plugin's race option with no value.
  Values for a plugin that no longer changes races are refused too, with "Set <label> to <value>"
  for each value the settings lack. A plugin stops changing races when, for example, it took its
  routine off with `unjoin_routine`.

Read race options in the sim, in `sim_reset`, a routine or a sim hook. Keep what the race needs in
plugin race state ([simulation.md](simulation.md)), as `docs/plugin_examples/wet_road/` does:

```gdscript
func _sim_reset(race: Race) -> void:
	@warning_ignore("integer_division")
	vars.grip = int(get_option("grip")) * 256 / 100
	vars.spray = bool(get_option("spray"))
```

## An option that switches the race's changes off

A plugin can change the race only while an option is on, for example by wrapping a routine only
then. When the option goes off, call `unjoin_routine(routine, fn)` outside a race to take the layer
off. The plugin then stops being a sim plugin when all of these are true:

- No routine layer, entity or attachment kind, state object, opponent driver or sim hook of the
  plugin is left.
- Its sim reason came from a routine layer.
- `plugin.cfg` gives it neither the `sim` nor the `track` layer.

Its races then enter the high score tables again, and its replays no longer name it.
