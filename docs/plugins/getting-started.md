Covers: game/modding/stunts_plugin.gd, game/modding/api/menus_api.gd (add_entry, show_message), game/modding/api/settings_api.gd (value), game/modding/api/files_api.gd (write_text), game/modding/plugin_info.gd, game/menu/plugins_page.gd, game/menu/plugin_settings.gd, docs/plugin_examples/

# Getting started

In this tutorial you build a plugin named Hello. It writes a line to the log for each race, adds a
button to the Options menu, has one setting, and saves a file when the game quits.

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
	log_info("loaded")


func _race_start(about: Dictionary) -> void:
	log_info("%s in %s" % [about["track"], about["car"]])
```

The entry script must extend `StuntsPlugin`. Before any of your code runs, the game sets its seven
groups: `files`, `settings`, `game_files`, `views`, `sound`, `input` and `race`. Every call your
plugin makes goes through them or through the entry object's own calls, such as `log_info`, `fail`
and `add_hook` ([stunts-plugin.md](stunts-plugin.md)).

`_plugin_loaded()` runs when the plugin switches on. The screen, the sound and the settings are
ready, but the menus are not made yet.

`_race_start` joins the `race_start` hook, because its name is `_` followed by the hook's name. The
hook gets a read-only Dictionary about the race ([hooks.md](hooks.md#race_start)). It only notifies,
so nothing it does changes the race.

`log_info` prints `[hello] ` before the text.

## 4. Try it

1. Launch the game from a terminal with `--plugins-dir` set to the parent folder:

	```
	./build/linux/stunts -- --data-dir=PATH --window=1920x1440 --plugins-dir=my_plugins
	```

	The log shows `Plugins: ..., Hello 1.0` and `[hello] loaded`.

2. Open **Options**, then **Plugins**. The page lists `Hello 1.0: On`. A plugin in the folder that
   `--plugins-dir` names starts on. A plugin from any other folder outside the game starts off, and
   the page warns once before the player switches one on ([index.md](index.md#where-plugins-live)).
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

The game makes the menus after `_plugin_loaded`, then passes a menus object to the `menus_ready`
hook. Add this method to `main.gd`:

```gdscript
func _menus_ready(menus: MenusApi) -> void:
	menus.add_entry("options", "hello.greet", {
		"label": "Hello",
		"run": func(_menu: Object) -> Variant:
			await menus.show_message("Hello from a plugin.")
			return null,
	}, "done")
```

`add_entry` puts the button on the Options menu, before the button with the id `"done"`. The game
awaits `run` when the player picks the button. `show_message` draws a box in the original's look and
waits for a key. Returning null shows the Options menu again ([menus.md](menus.md)).

Quit and launch the game again. **Options** now has a **Hello** button. Pick it, and a box says "Hello
from a plugin." until you press a key.

You do not remove the button when the plugin is switched off. The menus object records it as your
plugin's, and switch-off takes it out ([lifecycle.md](lifecycle.md)). Switch Hello off on the
Plugins page, and the button is gone.

## 6. Add a setting

1. Add an `[options]` section to `plugin.cfg`:

	```ini
	[options]
	greeting={"type": "choice", "label": "Greeting", "choices": ["Hello", "Howdy"], "default": "Hello"}
	```

2. Read the option with `settings.value` in the button's `run`:

	```gdscript
	func _menus_ready(menus: MenusApi) -> void:
		menus.add_entry("options", "hello.greet", {
			"label": "Hello",
			"run": func(_menu: Object) -> Variant:
				await menus.show_message("%s from a plugin." % settings.value("greeting"))
				return null,
		}, "done")
	```

	Read a setting each time you use it, and keep no copy. Then a change on the settings screen
	counts at once.

3. Quit and launch the game again, then open **Options**, then **Plugins**, and pick Hello. The game
   now asks **Switch Off**, **Settings** or **Back**.
4. Pick **Settings**. The screen shows `Greeting: Hello`. Pick it, and it shows `Greeting: Howdy`.
   The game saves the value at once.
5. Go back to **Options** and pick **Hello**. The box says "Howdy from a plugin."

[options.md](options.md) covers the option types, `settings.set_value`, the `setting_changed` hook
and race options.

## 7. Save a file at quit

Add this method to `main.gd`:

```gdscript
func _game_quit() -> void:
	files.write_text("last.txt", Time.get_datetime_string_from_system())
```

`game_quit` runs once, before the game quits. `files.write_text` writes to the plugin's data folder,
`user://plugin_data/hello/`, which the game makes on the first write. You name the file, never a
path. `files.read_text("last.txt", FilesApi.DATA)` reads it back.

Launch the game and quit it. The file `user://plugin_data/hello/last.txt` holds the date and time.
On Linux, `user://` is `~/.local/share/Stunts Improved/`.

## Next steps

- Read files beside `main.gd`, such as images, sounds and glTF models, with the `files` loaders,
  never with `load()`: [data-and-services.md](data-and-services.md).
- To change the race, such as its physics, its entities or a second driver, write a race plugin.
  Race code has rules of its own: [simulation.md](simulation.md).
- Keys and controller buttons are actions, not options: [input.md](input.md).
- [docs/plugin_examples/](../plugin_examples/) has one small plugin for each group, each a few dozen
  lines ([index.md](index.md#examples)).
