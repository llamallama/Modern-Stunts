Covers: game/modding/stunts_plugin.gd, game/modding/api/menus_api.gd (add_entry, show_message), game/modding/api/settings_api.gd (value), game/modding/api/files_api.gd (write_text), game/modding/plugin_info.gd, game/menu/plugins_page.gd, game/menu/plugin_settings.gd, docs/plugin_examples/

# Getting started

In this tutorial, you build a plugin named Hello. Hello does four things:

- It writes a line to the log for each race.
- It adds a button to the Options menu.
- It has one setting.
- It saves a file when the game quits.

You need a build of the game and the original Stunts files. You do not need the Godot editor. The
game compiles a plugin's GDScript files when it loads them.

## 1. Make the folder

In the folder that you launch the game from, make the folder `my_plugins/hello/`.

Later, you can move the plugin to a folder that the game searches, such as `plugins/` beside the
game ([index.md](index.md#search-folders)).

## 2. Write plugin.cfg

Write `my_plugins/hello/plugin.cfg`. It uses Godot's ConfigFile syntax, with a `[plugin]` section:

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

The table explains four of the keys:

| Key | Why it is there |
|---|---|
| `id` | Required. No other plugin may have it. It also names the plugin's settings section, `[plugin.hello]` in `user://settings.cfg`, and its data folder. |
| `api` | Required. The plugin API version, which is 1. |
| `entry` | Required. The entry script. |
| `requires` | The features that the plugin needs. A game without the race notifications of the `lifecycle` feature does not load Hello. |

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

The entry script must extend `StuntsPlugin`. Before any of your code runs, the game sets the entry
object's seven groups: `files`, `settings`, `game_files`, `views`, `sound`, `input`, and `race`. Every
call your plugin makes goes through a group or through the entry object's own calls, such as
`log_info`, `fail`, and `add_hook` ([stunts-plugin.md](stunts-plugin.md)).

The script has two methods:

| Method | When it runs |
|---|---|
| `_plugin_loaded()` | When the plugin switches on. The screen, the sound, and the settings are ready. At launch, the menus are not made yet. |
| `_race_start(about)` | When a race starts. The method joins the `race_start` hook, because its name is the hook's name with `_` in front. |

`race_start` gets a read-only dictionary about the race ([lifecycle.md](lifecycle.md#notifications-about-races)).
The hook only notifies, so nothing it does changes the race.

`log_info` puts `[hello] ` before the text.

## 4. Try it

1. Launch the game from a terminal. Set `--plugins-dir` to the folder that holds `hello/`:

	```
	./build/linux/modern-stunts -- --data-dir=PATH --plugins-dir=my_plugins
	```

	The log shows `[hello] loaded`, and a line that starts with `Plugins:` and names `Hello 1.0`.

2. Open **Options**, then **Plugins**. The page lists `Hello 1.0: On`.

	A plugin in the `--plugins-dir` folder starts on. A plugin from any other folder outside the
	game starts off ([index.md](index.md#plugins-from-outside-the-game)).

3. Pick **Hello 1.0: On**. The plugin switches off at once, and the line shows `Hello 1.0: Off`.
   Pick it again to switch it on.
4. Start a race. The log shows a line such as `[hello] DEFAULT in COUN`.

### If the plugin does not load

The log says why, with a line such as `Plugin hello (...) not loaded: ...`. The Plugins page shows
the reason too. A script error shows in the log above that line.

These are the usual causes:

- A required key is missing from `plugin.cfg`.
- `requires` names a feature that the game does not have.
- The entry script does not compile.
- The entry script does not extend `StuntsPlugin`.

The log also warns about two mistakes in hook methods:

- A method name is one or two letters away from a hook's name.
- A hook method takes the wrong number of arguments. The method does not join the hook.

## 5. Add an Options button

The game makes the menus after `_plugin_loaded`. Then it passes a menus object to the `menus_ready`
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

This code works as follows:

- `add_entry` puts the button on the Options menu, before the button with the id `"done"`.
- When the player picks the button, the game awaits `run`.
- `show_message` draws a box in the original's look and waits for a key.
- `run` returns null, so the Options menu shows again ([menus.md](menus.md)).

The game reads an edited script only at launch. Quit, and launch the game again. **Options** now
has a **Hello** button. Pick it, and a box says "Hello from a plugin." until you press a key.

You do not need to remove the button when the plugin switches off. The menus object records the
button as your plugin's, and switch-off takes it out ([lifecycle.md](lifecycle.md#what-switch-off-removes)).
Switch Hello off on the Plugins page, and the button is gone.

## 6. Add a setting

1. In the `[plugin]` section of `plugin.cfg`, add `"options"` to `requires`:

	```ini
	requires=["lifecycle", "options"]
	```

2. At the end of `plugin.cfg`, add an `[options]` section:

	```ini
	[options]
	greeting={"type": "choice", "label": "Greeting", "choices": ["Hello", "Howdy"], "default": "Hello"}
	```

3. In `main.gd`, read the option with `settings.value` in the button's `run`:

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

4. Quit, and launch the game again. Open **Options**, then **Plugins**, and pick Hello. The game
   now asks **Switch Off**, **Settings**, or **Back**.
5. Pick **Settings**. The screen shows `Greeting: Hello`. Pick that line, and it shows
   `Greeting: Howdy`. The game saves the value at once.
6. Go back to **Options**, and pick **Hello**. The box says "Howdy from a plugin."

[options.md](options.md) covers the option types, `settings.set_value`, the `setting_changed` hook,
and race options.

## 7. Save a file at quit

1. In the `[plugin]` section of `plugin.cfg`, add `"plugin_data"` to `requires`:

	```ini
	requires=["lifecycle", "options", "plugin_data"]
	```

2. Add this method to `main.gd`:

	```gdscript
	func _game_quit() -> void:
		files.write_text("last.txt", Time.get_datetime_string_from_system())
	```

3. Launch the game, and quit it. The file `user://plugin_data/hello/last.txt` now holds the date
   and time. On Linux, `user://` is `~/.local/share/Modern Stunts/`.

The `game_quit` hook runs once, before the game quits. `files.write_text` writes to the plugin's
data folder, `user://plugin_data/hello/`. The game makes the folder on the first write. You give a
file name, never a path. To read the file back in code, call
`files.read_text("last.txt", FilesApi.DATA)`.

## Next steps

| To do this | Read |
|---|---|
| Read files beside `main.gd`, such as images, sounds, and glTF models. Use the `files` loaders, never `load()`. | [data-and-services.md](data-and-services.md) |
| Change the race, such as its physics, its entities, or a second driver. Race code has rules of its own. | [simulation.md](simulation.md) |
| Add keys and controller buttons. These are actions, not options. | [input.md](input.md) |
| See one small plugin for each group but `race`, each a few dozen lines | [docs/plugin_examples/](../plugin_examples/) ([index.md](index.md#examples)) |
