extends StuntsPlugin
## An empty sample plugin: the entry script that plugin.cfg's `entry` names. PluginHost makes one
## object of it per launch when the plugin is on, before the menus are made. It never edits the game's
## files; it adds to the core's registries and joins its hooks (game/modding/stunts_plugin.gd).
## No flags or env vars.
##
## The parts:
##   extends StuntsPlugin  required; gives `host` (PluginHost), `info` (this plugin.cfg, PluginInfo),
##                         `game` (Game), path(), get_option() / set_option(), add_hook(),
##                         provide() / service(), data_dir(), the asset loaders, tag() and the
##                         log_* helpers, fail()
##   _plugin_loaded()      runs once, right after loading, in load order (dependencies first); the
##                         game's settings, sound and screen are up, the menus are not made yet
##   _<hook>(...)          a method per hook it joins (PluginHost.HOOKS has each one's kind and
##                         arguments); one a letter off a hook's name warns
##   _menus_ready(menus)   the "menus_ready" hook (AWAIT): the menus exist, the title is not up yet;
##                         the place to add to Menus.screens, Menus.menu_buttons, Menus.options_buttons
##   _race_start(race)     a CALL notification, as are _race_restart, _race_resume, _race_end,
##                         _replay_start and _game_quit: it returns at once and changes nothing in
##                         the race
## A hook of the race's simulation stays deterministic and runs at the fixed 20 Hz tick (no clock,
## no unseeded randomness, nothing from the frame rate), so replays play the same with it.


func _plugin_loaded() -> void:
	# e.g. remember how often the game was started with this plugin on (user://settings.cfg)
	# set_option("starts", int(get_option("starts", 0)) + 1)
	# e.g. a sound from this folder, not imported by Godot; without it the plugin takes itself out
	# var horn := load_sound("horn.wav")
	# if horn == null:
	# 	fail("no horn.wav")
	# 	return
	# e.g. something other plugins can use: service("sample.greeter") finds it
	# provide("sample.greeter", self)
	# e.g. check what the game offers before relying on it
	# if not host.has_feature("lifecycle"):
	# 	log_warning("no race notifications in this game")
	pass


func _menus_ready(_menus: Menus) -> void:
	# e.g. an Options menu button before Done that shows a dialog in the original's look:
	# _menus.add_option({
	# 	"id": "sample.hello",
	# 	"label": "Sample",
	# 	"run": func(menu: OptionsMenu, _config: Dictionary) -> Variant:
	# 		await Dialog.show(menu.screen, 1, true, "Hello from a plugin.]", -1, -1, Dialog.BORDER_COLOUR)
	# 		return null,
	# }, "done")
	pass


func _race_start(_race: Dictionary) -> void:
	# e.g. a line in the log for each race: "[sample] DEFAULT in COUN"
	# log_info("%s in %s" % [_race["track"], _race["car"]])
	pass


func _game_quit() -> void:
	# e.g. a file of its own in user://plugin_data/sample/ (a temporary folder in a scripted launch)
	# var f := FileAccess.open(data_dir().path_join("last.txt"), FileAccess.WRITE)
	# if f != null:
	# 	f.store_string(Time.get_datetime_string_from_system())
	pass
