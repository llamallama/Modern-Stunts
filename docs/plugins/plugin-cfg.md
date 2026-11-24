Covers: game/modding/plugin_info.gd, game/modding/plugin_host.gd (LAYERS, API_VERSION, _take_over, _ordered)

# plugin.cfg

The manifest is a ConfigFile-style text file named `plugin.cfg` in the plugin's folder, at most 1 MB.
The game reads it with `SidecarText`, which never builds objects: a value is null, a bool, a number, a
string, a `PackedStringArray`, or an array or dictionary of those at most two deep. `;` or `#` starts a comment.
Any other value makes the manifest unreadable. The file must be UTF-8: any other encoding is refused as "plugin.cfg is not UTF-8", and one with a NUL byte as "plugin.cfg holds a NUL byte". A trailing comma before `]`, `}` or the `)` of a `PackedStringArray` is allowed. Its `[plugin]` section
describes the plugin, and its optional `[options]` section declares the plugin's settings.
`PluginInfo.read` parses it, and the plugin object keeps the result as `info`.

A list can be a ConfigFile array, `["a", "b"]`, or one string with commas, `"a, b"`.

## [plugin]

| Key | Required | Default | Meaning |
|---|---|---|---|
| `id` | Yes | | Letters, digits, `_`, `-` and `.`, starting with a letter or a digit. Unique among the plugins found: the first one found keeps it. It names the settings section `[plugin.<id>]` and the data folder `user://plugin_data/<id>/`. |
| `name` | | The id | Shown on the Plugins page. At most 64 characters; more are cut. |
| `version` | | `""` | Any text of at most 32 characters (more are cut). Replays and `.TRX` tracks made with a sim or track plugin record it. The game refuses them when another version runs. |
| `api` | Yes | | The plugin API version the plugin was written for, as a whole number or a string of one, such as `"1"` (any other value, or one over 2^50, counts as 0, so the plugin does not load). The game loads plugins from `PluginHost.API_OLDEST` to `API_VERSION`, both 1. |
| `entry` | Yes | | The entry script, a `.gd` file relative to the folder of `plugin.cfg`. It must extend `StuntsPlugin`. |
| `layers` | | `[]` | What the plugin touches, from `input`, `menu`, `data`, `view`, `sound`, `sim` and `track`. Only `sim` and `track` change what the game does. A plugin with either counts for replays: replays record its id and version, its options are race options by default, and it switches only outside a race. A race with a `sim` plugin on never enters the high score tables. A plugin also counts as a sim plugin, whatever its layers, once it registers something that changes the race ([simulation.md](simulation.md)). The other layers are labels. A warning at load names a plugin that changes the race or adds track pieces while it loads but names neither `sim` nor `track`, and an unknown layer. |
| `requires` | | `[]` | Features the plugin needs ([features.md](features.md)). A game without one of them does not load it, whatever its `api`. |
| `depends` | | `[]` | Ids of plugins it needs. It loads after them, and not at all without them. Switching one of them off switches this plugin off first. |
| `after` | | `[]` | Ids it loads after when they are on. This sets the order only. |
| `before` | | `[]` | Ids it loads before when they are on. This sets the order only. |
| `description` | | `""` | One line about the plugin, at most 2048 characters (more are cut). |
| `default_on` | | `true` | With `false`, a plugin found stays off until the player switches it on on the Plugins page. Every shipped plugin but `wide_dash` sets it. |
| `takes_over` | | `{}` | Settings of an older plugin to take over once. See [takes_over](#takes_over). |
| `data` | | `[]` | Folders of game files put above the original's, relative to the folder of `plugin.cfg` ([data-and-services.md](data-and-services.md)). |
| `data_below` | | `[]` | Folders of game files put below the original's. They give only what the game folder lacks. A `data` or `data_below` entry is read as a relative path (`a/` and `./a` mean `a`, and `.` or `a/..` mean the plugin folder); an empty one, one that climbs above the plugin folder with `..`, a scheme, a backslash or a leading slash refuses the plugin. |

### Problems

An archive is mounted only when every entry is under `plugins/<folder>/` (or is an inert extra: a `README` or `LICENSE` file at the archive root, with no extension, `.txt` or `.md`, anything under a root `__MACOSX/` folder, or a `.DS_Store` file at any depth) with a clean path (no empty
or dot parts, no backslash, colon or leading slash, nothing the engine's path clean-up would change), no two folders in it differ only in case, no name is both a folder entry and a file, and no folder matches one of the game or of an earlier archive, ignoring
case. An empty folder entry is allowed; the file the engine mounts for it is never read. A `.pck` must be pack format 4, made by this engine version or an older one, with no flag
set but the relative file base, and no repeated, NUL or non-UTF-8
name. A `.zip` must have one consistent directory: its end record, central entries and local headers
agree, no name repeats, none is longer than 255 bytes, and none is encrypted. Bytes after the end
record are fine (the last end record found is the one used). It may not carry
data before it, a zip64 record, or the bytes `GDPC` anywhere (Godot would mount that as a
`.pck`; the page says to repack it). Folder entries are fine; the file the engine mounts under
each one's name is never listed or opened. Otherwise the Plugins page lists
it as broken.

A `plugin.cfg` that cannot be read, or has no valid `id`, is broken. It takes no id, and the Plugins
page lists it by its `name` or, without one, by its folder's name.

A manifest has a problem, and never loads, when its `api` is out of range, its `entry` is not a
`.gd` file, a `requires` feature is missing, or its id is taken. The Plugins page shows a broken
plugin or one with a problem greyed, with the reason. The log has a warning too, unless the plugin
is switched off.

A plugin can be fine and still not load at this launch. The causes are a missing dependency, a load
order that goes round in a circle, and an entry script that does not compile or does not extend
`StuntsPlugin`. The Plugins page lists it as "not loaded", with the reason. A plugin that took
itself out with `fail(why)` is listed as "failed".

### Load order

Each plugin loads after its `depends` and `after` plugins, and before its `before` plugins. Other
plugins keep the order in which the game found them:

1. The game's own plugins.
2. Each search folder's sub-folders, in name order.
3. That folder's archives, in name order.

The game skips every plugin whose order goes round in a circle. A plugin ordered only after a
skipped plugin loads anyway, with a warning. A plugin that depends on a skipped plugin is skipped.

The order is the same at every launch with the same files. Hooks of the same `order` run in it.

### takes_over

`takes_over` lets a plugin that replaces an older one, under a new id, keep that plugin's settings:

```ini
takes_over={"controller": {"steering": "on", "dead_zone": "stick_dead_zone"}}
```

Each key is an old plugin id. Its value maps each old key to one of this plugin's options, or to
`"on"`. At launch, whether this plugin is on or off, the game copies each value from the old
plugin's `[plugin.<old id>]` section, unless this plugin already has a value. An old key mapped to
`"on"` switches this plugin on when the old value was `true` and this plugin was never switched on
or off. The game then removes the old keys, so the copy happens once.
`game/plugins/analog_controls/plugin.cfg` uses it.

## [options]

Each key is an option: a Dictionary with `type`, `label` and `default`. `label` defaults to the
key and has at most 64 characters (more are cut). The plugin's settings screen shows the options in the order written.

```ini
[options]
copy_car={"type": "bool", "label": "Countach copy", "default": true}
greeting={"type": "choice", "label": "Greeting", "choices": ["Hello", "Howdy", "Ahoy"], "default": "Hello"}
times={"type": "int", "label": "Times", "min": 1, "max": 5, "default": 1}
look={"type": "choice", "label": "Puddles", "choices": ["Dark", "Light"], "default": "Dark", "race": false}
```

| Type | Keys | Default when `default` is missing |
|---|---|---|
| `"bool"` | `default`: true or false | false. A default that is not true or false leaves the option out. |
| `"choice"` | `choices`: a list of texts of at most 64 characters each, at most 256 (more are left off). `default`: one of them. The value is the text. | The first choice. A default not among the choices also becomes the first choice. |
| `"int"` | `min` and `max`: whole numbers (or their text) up to 2^50, min <= max. `step`: a whole number, default 1. `default`: in the range. | `min`. A default out of range is clamped. |

The optional `race` key, true or false, says whether the option changes the race. Without it, every
option of a plugin that counts for replays changes the race. Such a plugin has the `sim` or `track`
layer, a sim reason, or track pieces. The game records a race option's value in replays and in
`.TRX` tracks, and that value stands in for the setting while such a race runs
([options.md](options.md)).

The game leaves out an option it cannot read, with a warning. Examples are an option without a
type, a choice without choices, an int without `min` and `max` or with a `step` that is no whole number, a choice over 64 characters, and a bool or `race` that is not
true or false. A plugin can also declare options from code with `declare_option`.

Keys and controller buttons are not options. A plugin adds an action ([input.md](input.md)), and the
player binds it on the Controls pages.
