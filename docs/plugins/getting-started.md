Covers: docs/plugin_sample/plugin.cfg, docs/plugin_sample/main.gd, game/modding/stunts_plugin.gd, game/modding/plugin_info.gd

# Getting started

This page builds a small plugin from nothing: it logs each race, adds a button to the Options menu
and has one setting. It follows [docs/plugin_sample/](../plugin_sample/), which has the same layout
with every line commented out.

You need a build of the game and the original Stunts files. You do not need the Godot editor: plugin
scripts are plain GDScript files that the game compiles when it loads them.

## 1. Make the folder

Make a folder `hello` in one of the search folders ([index.md](index.md#where-plugins-live)), for
example `plugins/hello/` beside the executable. While you work on it, you can keep it anywhere and
launch with `--plugins-dir` pointing at its parent folder:

```
./build/linux/stunts -- --data-dir=PATH --window=1920x1440 --plugins-dir=my_plugins
```

## 2. Write plugin.cfg

`my_plugins/hello/plugin.cfg` is a Godot ConfigFile with a `[plugin]` section:

```ini
[plugin]
id="hello"
name="Hello"
version="1.0"
api=1
entry="main.gd"
layers=["menu"]
requires=["lifecycle"]
description="Logs each race and greets from the Options menu."
```

`id`, `api` and `entry` are required. The id must be unique, and is also the name of the plugin's
settings section (`[plugin.hello]` in `user://settings.cfg`) and of its data folder. `layers` are
labels of what the plugin touches; `"sim"` there would keep its races out of the high score tables.
`requires` lists the features it needs; a game without `lifecycle` (the race notifications) would not
load it. Every key is on [plugin-cfg.md](plugin-cfg.md).

## 3. Write the entry script

`my_plugins/hello/main.gd`:

```gdscript
extends StuntsPlugin


func _plugin_loaded() -> void:
	log_info("loaded, version %s" % info.version)


func _race_start(race: Dictionary) -> void:
	log_info("%s in %s" % [race["track"], race["car"]])
```

`extends StuntsPlugin` is required. The base class gives the plugin three variables, set before any
of its code runs: `host` (the `PluginHost`: other plugins, features, services), `info` (its manifest,
a `PluginInfo`: `id`, `name`, `version`, `dir` ...) and `game` (the `Game`: settings, sound, views,
input).

`_plugin_loaded()` runs once, right after the object is made. The screen, the sound and the settings
are up; the menus are not made yet.

`_race_start` is a hook: any method named `_` plus a hook's name joins that hook. `race_start` is a
CALL hook that gets a read-only Dictionary about the race (`track`, `car`, `opponent` and more; see
[hooks.md](hooks.md#race_start)). It only notifies: nothing it does changes the race. A method whose
name is a letter or two off a hook's name gets a warning in the log, as does one that takes the wrong
number of arguments (it is then not joined).

`log_info` prints `[hello] ` before the text. Run the game from a terminal to see it.

## 4. Try it

Launch the game. The log shows `Plugins: ..., Hello 1.0` and `[hello] loaded, version 1.0`. Options →
Plugins lists "Hello 1.0: On"; picking it switches it off at once, and on again. Start a race to see
the `race_start` line.

If the plugin does not load, the log says why (`Plugin hello (...) not loaded: ...`) and the
Plugins page shows the reason: a missing key, an unknown feature in `requires`, an entry script that
does not compile (the script error is printed above it) or does not extend `StuntsPlugin`.

## 5. Add an Options button

The menus are made after `_plugin_loaded`. The `menus_ready` hook (AWAIT) gets them:

```gdscript
func _menus_ready(menus: Menus) -> void:
	menus.add_option({
		"id": "hello.greet",
		"label": "Hello",
		"run": func(menu: OptionsMenu, _config: Dictionary) -> Variant:
			await Dialog.show(menu.screen, 1, true, "Hello from a plugin.]", -1, -1, Dialog.BORDER_COLOUR)
			return null,
	}, "done")
```

`add_option` puts the entry into `Menus.options_buttons` before the button with id `"done"`. `run`
is awaited when the button is picked; returning null shows the Options menu again. `Dialog.show`
draws a box in the original's look (`]` ends a line). The Options menu shows at most two plugin
buttons; the rest go to the Extras menu. See [menus.md](menus.md).

You do not have to remove the button when the plugin is switched off: the host records what each
plugin changed in the menus' tables and puts it back ([lifecycle.md](lifecycle.md#switching-off)).

## 6. Add a setting

Declare it in `plugin.cfg`:

```ini
[options]
greeting={"type": "choice", "label": "Greeting", "choices": ["Hello", "Howdy"], "default": "Hello"}
```

The Plugins page now asks Switch, Settings or Back for this plugin; Settings shows "Greeting: Hello"
and a pick goes to the next choice, saved at once. Read it with `get_option`:

```gdscript
			await Dialog.show(menu.screen, 1, true, "%s from a plugin.]" % get_option("greeting"), -1, -1, Dialog.BORDER_COLOUR)
```

See [options.md](options.md) for the option types, `set_option`, the `option_changed` hook and race
options.

## 7. Save something at quit

```gdscript
func _game_quit() -> void:
	var f := FileAccess.open(data_dir().path_join("last.txt"), FileAccess.WRITE)
	if f != null:
		f.store_string(Time.get_datetime_string_from_system())
```

`data_dir()` is the plugin's own folder, `user://plugin_data/hello/`, made when first asked for (a
temporary folder in a scripted launch). `game_quit` runs once, before the game quits.

## Where to go next

- Files beside `main.gd` (images, sounds, glTF models) are read with the loaders, never with
  `load()`: [data-and-services.md](data-and-services.md).
- Changing the race (physics, entities, a second driver) makes a sim plugin, with rules of its own:
  [simulation.md](simulation.md).
- Keys and controller buttons are actions, not options: [input.md](input.md).
- The example plugins in [docs/plugin_examples/](../plugin_examples/) each cover one area in a
  hundred or two lines.
