Covers: docs/plugin_sample/plugin.cfg, docs/plugin_sample/main.gd, game/modding/stunts_plugin.gd, game/modding/plugin_info.gd, game/menu/plugins_page.gd, game/menu/plugin_settings.gd

# Getting started

In this tutorial you build a plugin named Hello. It writes a line to the log for each race, adds a
button to the Options menu, has one setting, and saves a file when the game quits.
[docs/plugin_sample/](../plugin_sample/) has the same layout, with every line commented out.

You need a build of the game and the original Stunts files. You do not need the Godot editor. The
game compiles a plugin's GDScript files when it loads them.

## 1. Make the folder

Make the folder `my_plugins/hello/` in the folder you launch the game from. Later you can move the
plugin to one of the folders the game searches ([index.md](index.md)), such as `plugins/` beside the
executable.

## 2. Write plugin.cfg

Write `my_plugins/hello/plugin.cfg`. It is a Godot ConfigFile with a `[plugin]` section:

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

`id`, `api` and `entry` are required. The id must be unique. It also names the plugin's settings
section, `[plugin.hello]` in `user://settings.cfg`, and its data folder. `requires` lists the
features the plugin needs: a game without the race notifications of `lifecycle` does not load it.
[plugin-cfg.md](plugin-cfg.md) lists every key.

## 3. Write the entry script

Write `my_plugins/hello/main.gd`:

```gdscript
extends StuntsPlugin


func _plugin_loaded() -> void:
	log_info("loaded, version %s" % info.version)


func _race_start(race: Dictionary) -> void:
	log_info("%s in %s" % [race["track"], race["car"]])
```

The entry script must extend `StuntsPlugin`. The game sets three variables before any of your code
runs:

- `host`: the `PluginHost`, for other plugins, features and services.
- `info`: your manifest, a `PluginInfo` with `id`, `name`, `version`, `dir` and more.
- `game`: the `Game`, for settings, sound, views and input.

`_plugin_loaded()` runs when the plugin loads. The screen, the sound and the settings are ready, but
the menus are not made yet.

`_race_start` joins the `race_start` hook, because its name is `_` followed by the hook's name. The
hook gets a read-only Dictionary about the race ([hooks.md](hooks.md#race_start)). It only notifies,
so nothing it does changes the race.

`log_info` prints `[hello] ` before the text.

## 4. Try it

1. Launch the game from a terminal with `--plugins-dir` set to the parent folder:

	```
	./build/linux/stunts -- --data-dir=PATH --window=1920x1440 --plugins-dir=my_plugins
	```

	The log shows `Plugins: ..., Hello 1.0` and `[hello] loaded, version 1.0`.

2. Open **Options**, then **Plugins**. The page lists `Hello 1.0: On`.
3. Pick it. The plugin switches off at once, and the line shows `Hello 1.0: Off`. Pick it again to
   switch it on.
4. Start a race. The log shows a line such as `[hello] DEFAULT in COUN`.

If the plugin does not load, the log says why with a line such as `Plugin hello (...) not loaded:
...`, and the Plugins page shows the reason. The usual causes are a missing key, an unknown feature
in `requires`, and an entry script that does not compile or does not extend `StuntsPlugin`. A
script error is printed above that line.

A method whose name is one or two letters off a hook's name gets a warning in the log. So does a hook
method that takes the wrong number of arguments, and the game does not join it.

## 5. Add an Options button

The game makes the menus after `_plugin_loaded`, then passes them to the `menus_ready` hook. Add this
method to `main.gd`:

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

`add_option` puts the button before the button with the id `"done"`. The game awaits `run` when the
player picks the button. `Dialog.show` with kind 1 draws a box in the original's look and waits for
a key. `]` ends a line ([menus.md](menus.md#dialog-boxes)). Returning null shows the Options menu
again.

Quit and launch the game again. **Options** now has a **Hello** button. Pick it: a box says "Hello
from a plugin." until you press a key.

You do not remove the button when the plugin is switched off. The host records what each plugin
changes in the menus' tables and undoes it ([lifecycle.md](lifecycle.md)). Switch Hello off on the
Plugins page, and the button is gone.

## 6. Add a setting

1. Add an `[options]` section to `plugin.cfg`:

	```ini
	[options]
	greeting={"type": "choice", "label": "Greeting", "choices": ["Hello", "Howdy"], "default": "Hello"}
	```

2. Read the option with `get_option` in the button's `run`:

	```gdscript
	func _menus_ready(menus: Menus) -> void:
		menus.add_option({
			"id": "hello.greet",
			"label": "Hello",
			"run": func(menu: OptionsMenu, _config: Dictionary) -> Variant:
				await Dialog.show(menu.screen, 1, true, "%s from a plugin.]" % get_option("greeting"), -1, -1, Dialog.BORDER_COLOUR)
				return null,
		}, "done")
	```

3. Quit and launch the game again, then open **Options**, then **Plugins**, and pick Hello. The game
   now asks **Switch Off**, **Settings** or **Back**.
4. Pick **Settings**. The screen shows `Greeting: Hello`. Pick it, and it shows `Greeting: Howdy`.
   The game saves the value at once.
5. Go back to **Options** and pick **Hello**. The box says "Howdy from a plugin."

[options.md](options.md) covers the option types, `set_option`, the `option_changed` hook and race
options.

## 7. Save a file at quit

Add this method to `main.gd`:

```gdscript
func _game_quit() -> void:
	var f := FileAccess.open(data_dir().path_join("last.txt"), FileAccess.WRITE)
	if f != null:
		f.store_string(Time.get_datetime_string_from_system())
```

`game_quit` runs once, before the game quits. `data_dir()` is the plugin's own folder,
`user://plugin_data/hello/`, which the game makes the first time you ask for it.

Launch the game and quit it. The file `user://plugin_data/hello/last.txt` holds the date and time.
On Linux, `user://` is `~/.local/share/godot/app_userdata/Stunts Improved/`.

## Next steps

- Read files beside `main.gd`, such as images, sounds and glTF models, with the plugin's loaders,
  never with `load()`: [data-and-services.md](data-and-services.md).
- To change the race, such as its physics, its entities or a second driver, write a sim plugin. Sim
  plugins have rules of their own: [simulation.md](simulation.md).
- Keys and controller buttons are actions, not options: [input.md](input.md).
- Each example plugin in [docs/plugin_examples/](../plugin_examples/) covers one area in 40 to 220
  lines.
