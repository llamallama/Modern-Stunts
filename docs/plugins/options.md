Covers: game/modding/api/settings_api.gd, game/modding/plugin_info.gd (options, add_option, affects_race, fit_value), game/modding/plugin_host.gd (option_value, set_setting, race options), game/menu/plugin_settings.gd, game/menu/plugins_page.gd, docs/formats.md (.RPX, .TRX), docs/plugin_examples/settings/

# Options

A plugin keeps its settings through the `settings` group. An option is a setting that the plugin's
settings screen shows. You declare options in the `[options]` section of `plugin.cfg`, or add them
from code. The game keeps every setting's value in `user://settings.cfg`, in the section
`[plugin.<id>]`. [docs/plugin_examples/settings/](../plugin_examples/settings/) shows the calls on
this page.

## Declaring options

In `plugin.cfg`, each key is an option. [plugin-cfg.md](plugin-cfg.md#options) lists the types and
their keys.

```ini
[options]
grip={"type": "int", "label": "Grip %", "min": 30, "max": 100, "step": 10, "default": 70}
spray={"type": "bool", "label": "Spray", "default": true}
look={"type": "choice", "label": "Puddles", "choices": ["Dark", "Light"], "default": "Dark", "race": false}
```

From code, while the plugin is on, call `settings.add`:

```gdscript
settings.add("laps", {"type": "int", "label": "Laps", "min": 1, "max": 9, "default": 3})
```

`settings.add` returns false, with a warning, for an empty or taken key and for a spec it cannot
use. To change an option that `add` added, take it out with `settings.remove(key)` and add it again.
Switch-off removes the options added from code, and keeps their saved values. A plugin that is off
runs no code, so its settings screen then shows only the `plugin.cfg` options. Use `plugin.cfg`
unless the options depend on what the plugin finds when it switches on.

`settings.spec_of(key)` gives an option's spec, and an empty Dictionary for a key that is not an
option.

## The settings screen

A plugin with options gets **Switch**, **Settings** and **Back** on the Plugins page. **Settings**
lists each option as `label: value`. Picking an option changes it:

- A bool switches between On and Off.
- A choice goes to the next choice, and from the last back to the first.
- An int opens **Lower**, **Higher** and **Done**, which change it by its `step` within `min` and
  `max`.

The game saves the new value at once. For an int, it saves when that dialog closes. When the value
changed, the game then runs the plugin's `setting_changed` hook with the key and the new value. The
hook reports only the plugin's own settings:

```gdscript
func _setting_changed(key: String, value: Variant) -> void:
	log_info("%s is now %s" % [key, value])
```

Use the hook only for work that must happen at once, such as a reset. Everything else reads the
setting when it needs it.

## Reading and writing

```gdscript
var n := int(settings.value("times"))          # the saved value, else the option's default
var x = settings.value("not_declared", 5)      # the saved value, else 5
settings.set_value("starts", int(settings.value("starts", 0)) + 1)
```

Read a setting with `settings.value(key)` each time you use it, and keep no copy. It is cheap enough
to call each frame or tick. Without a default, an unset option gives its declared default. The
value of an option comes fitted to its spec: an int clamped to its range, and any other wrong value
replaced with the default. The settings file keeps Godot Variants, so convert a value to the type
you expect with `int()`, `bool()` or `str()`.

`settings.set_value` saves at once. It returns false, with a warning, for a value that the option
does not take. A setting that is no option holds a bool, a number, a string, or an array or
dictionary of those, and only options show on the settings screen. When the value is new,
`set_value` runs `setting_changed`, as the settings screen does. A `set_value` of the same key from
inside its own `setting_changed` call saves without running the hook again. Arrays and Dictionaries
come back as copies, so change the copy and set it again.

## Race options

A race option is an option that changes the race. It must have the same value whenever that race is
played, or a replay plays differently from the drive. These options are race options:

- An option with `"race": true`.
- An option without `race`, when its plugin is a race plugin or a track plugin
  ([lifecycle.md](lifecycle.md#plugins-that-change-races)).

Give `"race": false` to every option that the race does not read, such as a look, a dead zone or a
controller choice.

The game handles race options in four ways:

- **It records them.** A replay made with race or track plugins gets a `.RPX` sidecar beside the
  `.RPL`. Its `[options.<id>]` sections hold each race option's value at the race's start. A track
  that the editor saves with plugin pieces gets a `.TRX` sidecar. It holds the race options of its
  pieces' plugins, with their values when the editor saved the track.
  [docs/formats.md](../formats.md) has both formats.
- **It uses them in place of the settings.** While a race runs, `settings.value` gives the race's
  value. For a replay, that is the recorded value. For a track with plugin pieces, it is the `.TRX`
  value. Otherwise it is the setting's value at the race's start. So a `set_value` during a race
  changes the next race, and **Restart** plays the same as the drive. The settings themselves do not
  change.
- **It fits them.** `settings.value` gives a race option only values that the option takes.
- **It checks them.** The game refuses a replay or a track whose recorded values do not fit the
  running plugins, and shows the reasons in a dialog. The reasons are values for a plugin that the
  file does not name, an option that is missing or is not a race option, a value that the option
  does not take, and a named plugin's race option with no value. Values for a plugin that no longer
  changes races are refused too, with "Set <label> to <value>" for each value the settings lack.

Read race options in race code: in `_sim_reset`, a routine wrap or a race hook. Keep what the race
needs in plugin race state ([simulation.md](simulation.md)), as
[docs/plugin_examples/race/](../plugin_examples/race/) does with its Grip option:

```gdscript
func _sim_reset(sim: SimApi) -> void:
	var grip := int(settings.value("grip")) * 256 / 100
	for car in 2:
		sim.set_grip(car, grip)
```
