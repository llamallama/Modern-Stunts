Covers: game/modding/plugin_info.gd, game/modding/plugin_host.gd (LAYERS, API_VERSION, _starts_on, _ordered)

# plugin.cfg

`plugin.cfg` is the plugin's manifest, in the plugin's folder. `PluginInfo.read` reads it.

## File format

The file uses Godot's ConfigFile syntax, with these limits:

- The file is UTF-8.
- A value is null, a bool, a number, a string, a `PackedStringArray`, or an array or dictionary of
  these. Arrays and dictionaries nest at most two deep. Any other value, such as a `Vector2`, makes
  the file unreadable.
- `;` or `#` starts a comment, which runs to the end of the line.
- A list value can be an array, `["a", "b"]`, or one string with commas, `"a, b"`.

The game reads the file with `SidecarText`, which never builds objects. `SidecarText` and
`PluginInfo.read` hold the size limit and the other rules.

The file has two sections:

| Section | Required | Contents |
|---|---|---|
| `[plugin]` | Yes | What the plugin is |
| `[options]` | No | The plugin's settings |

## [plugin]

| Key | Required | Default | Meaning |
|---|---|---|---|
| `id` | Yes | | Letters, digits, `_`, `-`, and `.`, starting with a letter or a digit. The first plugin found with an id keeps it. The id names the settings section `[plugin.<id>]` in `user://settings.cfg` and the data folder `user://plugin_data/<id>/`. |
| `name` | No | The id | The name on the Plugins page |
| `version` | No | `""` | Any text. Replays and `.TRX` tracks made with a race or track plugin record it, and play only with that version. |
| `api` | Yes | | The plugin API version the plugin was written for, as a whole number or a string of one, such as `"1"` ([index.md](index.md#api-version-and-features)) |
| `entry` | Yes | | The entry script, a `.gd` file relative to the folder of `plugin.cfg`. It must extend `StuntsPlugin`. |
| `device_check` | No | `""` | A `.gd` script, relative to the folder of `plugin.cfg`, that tests the device at launch, whether the plugin is on or off ([lifecycle.md](lifecycle.md#unavailable-on-this-device)) |
| `layers` | No | `[]` | What the plugin touches ([Layers](#layers)) |
| `requires` | No | `[]` | The features the plugin needs ([features.md](features.md)). A game without one of them does not load the plugin, whatever its `api`. |
| `depends` | No | `[]` | The ids of plugins this plugin needs. It loads after them, and does not load without them. Switching one of them off switches this plugin off first. |
| `after` | No | `[]` | The ids of plugins it loads after, when they are on. This sets the order only. |
| `before` | No | `[]` | The ids of plugins it loads before, when they are on. This sets the order only. |
| `description` | No | `""` | One line about the plugin |
| `default_on` | No | `true` | Whether the plugin is on before the player first switches it. Only the game's own plugins and plugins in the `--plugins-dir` folder follow it. Every other plugin starts off ([index.md](index.md#plugins-from-outside-the-game)). |
| `data` | No | `[]` | Folders of game files put above the original's ([data-and-services.md](data-and-services.md)) |
| `data_below` | No | `[]` | Folders of game files put below the original's. They give only what the game folder lacks. |

Text keys are cut to the lengths in the `MAX_*` constants of `PluginInfo`.

A `data` or `data_below` folder is a relative path inside the plugin's folder. `.` is the plugin's
folder itself. Any other path gives the plugin a problem. `PluginInfo._clean_folders` holds the
rule.

### Layers

| Layer | Effect |
|---|---|
| `sim` | The plugin is a race plugin. |
| `track` | The plugin is a track plugin. |
| `input`, `menu`, `data`, `view`, and `sound` | None. These layers are labels. |

A race plugin or a track plugin changes races:

- Replays record its id and version.
- Its options are race options, unless an option says otherwise.
- It switches on and off only outside a race.

A race plugin's times go in the track's `.HIX`, never its `.HIG`.

A plugin can also become a race or track plugin by what it does, whatever its layers
([lifecycle.md](lifecycle.md#plugins-that-change-races)). The log warns when a plugin becomes one
while it loads and its layers name neither `sim` nor `track`. The log also warns about an unknown
layer.

## Why a plugin does not load

The Plugins page shows why a plugin does not load:

| Case | Causes | Plugins page |
|---|---|---|
| Unreadable | The game cannot read `plugin.cfg`, or it has no valid `id`. | Greyed, with the reason, under its `name` or its folder's name |
| Problem | Its `api` is out of range. Its `entry` is not a `.gd` file. A `data` folder is not a relative path inside the plugin. A `requires` feature is missing. Its id is taken. | Greyed, with the reason. It never loads. |
| Not loaded | A `depends` plugin is not loading. Its load order goes round in a circle. Its entry script is missing, does not compile, or does not extend `StuntsPlugin`. | "On, not loaded" and the reason |
| Failed | It took itself out with `fail(why)` ([lifecycle.md](lifecycle.md#failing)). | "failed" and the reason |
| Unavailable | Its `device_check` said no, or it took itself out with `unavailable(why)` ([lifecycle.md](lifecycle.md#unavailable-on-this-device)). | Not listed until the next launch. The log gives the reason. |

An unreadable plugin or one with a problem also gets a warning in the log, unless it is switched
off. A plugin that is not loaded always gets a warning.

## Load order

Each plugin loads after its `depends` and `after` plugins, and before its `before` plugins. Other
plugins keep the order in which the game found them:

1. The game's own plugins, in folder name order.
2. For each search folder, its plugin folders, in name order.
3. Then that search folder's archives, in name order.

The order is the same at every launch with the same files. Hooks of the same `order` run in load
order.

When the load order goes round in a circle, the game skips every plugin in the circle. A plugin
that names a skipped plugin gets one of these results:

| Where it names the skipped plugin | Result |
|---|---|
| `after` or `before` | It loads anyway, with a warning. |
| `depends` | It is skipped too. |

## [options]

Each key of `[options]` is one option, and its value is a dictionary. The plugin's settings screen
shows the options in the order written.

```ini
[options]
copy_car={"type": "bool", "label": "Countach copy", "default": true}
greeting={"type": "choice", "label": "Greeting", "choices": ["Hello", "Howdy", "Ahoy"], "default": "Hello"}
times={"type": "int", "label": "Times", "min": 1, "max": 5, "default": 1}
look={"type": "choice", "label": "Puddles", "choices": ["Dark", "Light"], "default": "Dark", "race": false}
```

Every option takes these keys:

| Key | Required | Meaning |
|---|---|---|
| `type` | Yes | `"bool"`, `"choice"`, or `"int"` |
| `label` | No | The name on the settings screen. The default is the key. |
| `default` | No | The value before the player changes it. The table below gives the default for each type. |
| `race` | No | `true` when the option changes the race, `false` when it does not ([Race options](#race-options)) |

Each type takes its own keys:

| Type | Key | Meaning |
|---|---|---|
| `"bool"` | `default` | `true` or `false`. Without it, false. |
| `"choice"` | `choices` | A list of texts. Required. The value is one of the texts. |
| `"choice"` | `default` | One of the choices. Without it, or when it is not a choice, the first choice. |
| `"int"` | `min`, `max` | Whole numbers, or their text, with `min` at most `max`. Both are required. |
| `"int"` | `step` | A whole number. The settings screen moves the value by it. Without it, 1. |
| `"int"` | `default` | Without it, `min`. A default out of range is clamped. |

The game leaves out an option that it cannot read, with a warning. `PluginInfo.add_option` holds the
rules. A plugin can also add options from code with `settings.add`, which takes the same
dictionary ([options.md](options.md)).

### Race options

Without the `race` key, every option of a race plugin or a track plugin changes the race. The game
records the value of a race option in replays and in `.TRX` tracks. While such a race runs, the
recorded value takes the place of the setting ([options.md](options.md)).

### Keys and buttons

Keys and controller buttons are not options. A plugin adds an action ([input.md](input.md)), and
the player binds it on the Controls pages.
