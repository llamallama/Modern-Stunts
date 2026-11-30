Covers: game/modding/api/settings_api.gd, game/modding/plugin_info.gd (options, add_option, affects_race, fit_value), game/modding/plugin_host.gd (option_value, set_setting, race options), game/menu/plugin_settings.gd, game/menu/plugins_page.gd, docs/formats.md (.RPX, .TRX), docs/plugin_examples/settings/

# Options

A plugin keeps its settings through the `settings` group. An option is a setting that the plugin's
settings screen shows. You declare options in the `[options]` section of `plugin.cfg`, or add them
from code. The game keeps every setting's value in `user://settings.cfg`, in the section
`[plugin.<id>]`.

[docs/plugin_examples/settings/](../plugin_examples/settings/) shows the calls on this page.

## Declare options in plugin.cfg

In `plugin.cfg`, each key of `[options]` is an option. [plugin-cfg.md](plugin-cfg.md#options) lists the
types and their keys.

```ini
[options]
grip={"type": "int", "label": "Grip %", "min": 50, "max": 100, "step": 10, "default": 100}
spray={"type": "bool", "label": "Spray", "default": true}
look={"type": "choice", "label": "Puddles", "choices": ["Dark", "Light"], "default": "Dark", "race": false}
```

Use `plugin.cfg` unless the options depend on what the plugin finds when it switches on.

## Add options from code

While the plugin is on, call `settings.add`:

```gdscript
settings.add("laps", {"type": "int", "label": "Laps", "min": 1, "max": 9, "default": 3})
```

| Call | Does |
|---|---|
| `settings.add(key, spec)` | Adds an option. The spec has the keys of a `plugin.cfg` option. |
| `settings.remove(key)` | Takes out an option that `add` added |
| `settings.spec_of(key)` | Returns an option's spec, or an empty Dictionary for a key that is not an option |

`settings.add` returns false, with a warning, for an empty or taken key and for a spec it cannot use.
`settings.remove` returns false, with a warning, for an option that `add` did not add. To change an
option that `add` added, remove it and add it again.

Switch-off removes the options added from code. Their saved values stay. A plugin that is off runs
no code, so its settings screen then shows only the `plugin.cfg` options.

## The settings screen

A plugin with options gets **Switch**, **Settings**, and **Back** on the Plugins page. **Settings**
lists each option as `label: value`, ten to a page. Picking an option changes it:

| Type | A pick |
|---|---|
| bool | Switches between On and Off |
| choice | Goes to the next choice, and from the last back to the first |
| int | Opens **Lower**, **Higher**, and **Done**, which change it by its `step` within `min` and `max` |

The game saves the new value at once. For an int, it saves when that dialog closes.

### The setting_changed hook

When a value changes, the game runs the plugin's `setting_changed` hook with the key and the new
value. The hook reports only the plugin's own settings:

```gdscript
func _setting_changed(key: String, value: Variant) -> void:
	log_info("%s is now %s" % [key, value])
```

Use the hook only for work that must happen at once, such as a reset. Everything else reads the
setting when it needs it.

## Read a setting

```gdscript
var grip := int(settings.value("grip"))        # the saved value, else the option's default
var x = settings.value("not_declared", 5)      # the saved value, else 5
```

`settings.value(key, default := null)` returns the saved value. Without a saved value, it returns
`default` when given, else the option's declared default.

Read a setting each time you use it, and keep no copy. The call is cheap enough for each frame or
tick. The value follows these rules:

- An option's value comes fitted to its spec. An int is clamped to its range. Any other wrong value
  becomes the default.
- The settings file keeps Godot Variants. Convert a value to the type you expect with `int()`,
  `bool()` or `str()`.
- Arrays and Dictionaries come back as copies. Change the copy and set it again.

## Write a setting

```gdscript
settings.set_value("starts", int(settings.value("starts", 0)) + 1)
```

`settings.set_value(key, value)` saves at once. It follows these rules:

- For an option, it returns false, with a warning, for a value that the option does not take.
- A setting that is not an option holds a bool, a number, a string, or an array or dictionary of
  those. Only options show on the settings screen.
- When the value is new, `set_value` runs `setting_changed`, as the settings screen does.
- A `set_value` of the same key from inside its own `setting_changed` call saves without running the
  hook again.

## Race options

A race option is an option that changes the race. It must have the same value whenever that race is
played, or a replay plays differently from the drive.

### Which options are race options

| Option | Race option |
|---|---|
| With `"race": true` | Yes |
| With `"race": false` | No |
| Without `race`, in a race plugin or a track plugin | Yes |
| Without `race`, in any other plugin | No |

[lifecycle.md](lifecycle.md#plugins-that-change-races) says which plugins are race plugins and track
plugins. Give `"race": false` to every option that the race does not read, such as a look, a dead
zone, or a controller choice.

### Recorded values

The game records the race options of race and track plugins in sidecar files.
[docs/formats.md](../formats.md) has both formats.

| File | Beside | Holds |
|---|---|---|
| `.RPX` | A replay's `.RPL` | Each race option's value at the race's start, in `[options.<id>]` sections |
| `.TRX` | A track with plugin pieces | The race options of its pieces' plugins, with their values when the editor saved the track |

### Values during a race

While a race runs, `settings.value` gives a race option the race's value:

| Race | Value |
|---|---|
| A replay | The value recorded in the `.RPX` |
| A track with plugin pieces | The value in the `.TRX` |
| Any other race | The setting's value at the race's start |

So a `set_value` during a race saves the value at once, but the value takes effect from the next
race. **Restart** plays the same as the drive. Options that are not race options give their saved
value.

### Refused files

The game refuses a replay or a track whose recorded values do not fit the running plugins. It shows
the reasons in a dialog. `PluginHost.race_option_problem` holds the rules.

### Read race options in race code

Read race options in race code: in `_sim_reset`, a routine wrap, or a race hook. Keep what the race
needs in plugin race state ([simulation.md](simulation.md)).
[docs/plugin_examples/race/](../plugin_examples/race/) does this with its Grip option:

```gdscript
# docs/plugin_examples/race/main.gd, shortened
func _sim_reset(sim: SimApi) -> void:
	var grip := int(settings.value("grip")) * 256 / 100
	for car in 2:
		sim.set_grip(car, grip)
```
