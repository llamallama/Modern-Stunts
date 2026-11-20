Covers: game/modding/plugin_info.gd, game/modding/plugin_host.gd (LAYERS, API_VERSION, _take_over)

# plugin.cfg

The manifest is a Godot ConfigFile named `plugin.cfg` in the plugin's folder. The `[plugin]` section
describes the plugin; the optional `[options]` section declares its settings. `PluginInfo.read`
parses it; `PluginInfo` keeps the result as `info` on the plugin object.

Lists can be written as ConfigFile arrays (`["a", "b"]`) or as one comma-separated string
(`"a, b"`).

## [plugin]

| Key | Required | Default | Meaning |
|---|---|---|---|
| `id` | yes | | Letters, digits, `_`, `-` and `.`, starting with a letter or digit. Unique among the plugins found (the first found keeps it). Names the settings section `[plugin.<id>]` and the data folder `user://plugin_data/<id>/`. |
| `name` | | the id | Shown on the Plugins page. |
| `version` | | `""` | Any text. Replays and `.TRX` tracks made with a sim or track plugin record it, and are refused when another version runs. |
| `api` | yes | | The plugin API version it was written for: a number, or a string of one (`"1"`). The game loads plugins from `PluginHost.API_OLDEST` to `API_VERSION` (both 1). |
| `entry` | yes | | Its script (`.gd`), relative to the folder of `plugin.cfg`. It must extend `StuntsPlugin`. |
| `layers` | | `[]` | What it touches, from `input`, `menu`, `data`, `view`, `sound`, `sim`, `track`. Advisory labels, not enforced, but two rules go by them: a plugin with `sim` or `track` counts for replays (its id and version are recorded, its options are race options by default, it switches only outside a race), and a race with a `sim` plugin on never enters the high score tables. An unknown layer warns. |
| `requires` | | `[]` | Features it needs ([features.md](features.md)). A game without one does not load it, whatever its `api`. |
| `depends` | | `[]` | Ids of plugins it needs. It loads after them, and not at all without them. Switching one of them off switches it off first. |
| `after` | | `[]` | Ids it loads after when they are on (order only). |
| `before` | | `[]` | Ids it loads before when they are on (order only). |
| `description` | | `""` | One line about it. |
| `default_on` | | `true` | `false`: a plugin found stays off until switched on on the Plugins page. The shipped plugins that change the race use this. |
| `takes_over` | | `{}` | Settings of an older plugin to take over once (see below). |
| `data` | | `[]` | Folders, relative to `plugin.cfg`'s, of game files put above the original's ([data-and-services.md](data-and-services.md#game-file-layers)). |
| `data_below` | | `[]` | Folders of game files put below the original's: they only give what the game folder lacks. |

### Problems

A `plugin.cfg` that cannot be read, or has no valid `id`, is broken: it takes no id and is listed with
its folder's name. A manifest with another `api`, no `.gd` entry, or a `requires` feature the game
lacks has a problem and never loads. Either way the Plugins page shows it greyed with the reason, and
the log has a warning.

A plugin that is fine but did not load this launch (a dependency missing, a load-order circle, an
entry script that does not compile or does not extend `StuntsPlugin`) is listed as "not loaded" with
the reason. One that took itself out with `fail(why)` is listed as "failed".

### Load order

Plugins load so that each comes after its `depends` and `after` and before its `before`; otherwise in
the order found (the game's own plugins first, then each search folder's sub-folders in name order,
then its archives in name order). Plugins whose order goes round in a circle are all skipped. A plugin
only ordered after a skipped one loads anyway (with a warning); one that depends on it is skipped.
The order is the same every launch, and decides the order hooks of the same `order` run in.

### takes_over

For a plugin that replaces an older one under a new id:

```ini
takes_over={"controller": {"steering": "on", "dead_zone": "dead_zone"}}
```

For each old plugin id, each old key maps to one of this plugin's options, or to `"on"`. At load, a
value the old plugin's `[plugin.<old id>]` section has is copied to this plugin's option, unless this
plugin already has one; `"on"` switches this plugin on when the old value was `true` and this plugin
has never been switched on or off. The old keys are then forgotten, so it happens once. This runs
whether the plugin is on or off. `game/plugins/analog_steering/plugin.cfg` uses it.

## [options]

Each key is an option, a Dictionary with `type`, `label` (default: the key) and `default`, in the
order written; they show in that order on the plugin's settings screen.

```ini
[options]
copy_car={"type": "bool", "label": "Countach copy", "default": true}
greeting={"type": "choice", "label": "Greeting", "choices": ["Hello", "Howdy", "Ahoy"], "default": "Hello"}
times={"type": "int", "label": "Times", "min": 1, "max": 5, "default": 1}
look={"type": "choice", "label": "Puddles", "choices": ["Dark", "Light"], "default": "Dark", "race": false}
```

| Type | Keys | Default when missing or invalid |
|---|---|---|
| `"bool"` | `default` true or false | false |
| `"choice"` | `choices` (a list of texts); `default` one of them; the value is kept as the text | the first choice |
| `"int"` | `min`, `max` (integers, min <= max), `step` (default 1); `default` in the range | min |

`race` (bool) says whether the option changes the race. Without it, every option of a plugin that
counts for replays (layers `sim` or `track`, a sim reason, or track pieces) does. A race option's
value is recorded in replays and in `.TRX` tracks, and those values stand in for the settings while
such a race runs. See [options.md](options.md).

An option that cannot be read (no type, a choice without choices, an int without min and max) is left
out with a warning. Options can also be declared from code with `declare_option`.

Keys and controller buttons are not options: a plugin adds an action ([input.md](input.md)) and the
player binds it on the Controls pages.
