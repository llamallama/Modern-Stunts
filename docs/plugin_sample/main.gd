extends StuntsPlugin
## An empty sample plugin, the script plugin.cfg's `entry` names; a method named
## _<hook> joins that hook (docs/plugins/getting-started.md walks through it).


## Runs once after loading, dependencies first; the menus are not made yet.
func _plugin_loaded() -> void:
	# e.g. count the starts with this plugin on (user://settings.cfg)
	# set_option("starts", int(get_option("starts", 0)) + 1)

	# e.g. a sound from this folder; without it the plugin takes itself out
	# var horn := load_sound("horn.wav")

	# if horn == null:
	# 	fail("no horn.wav")

	# e.g. something other plugins can use: service("sample.greeter") finds it
	# provide("sample.greeter", self)

	# e.g. check what the game offers before relying on it
	# if not host.has_feature("lifecycle"): log_warning("no race notifications")
	pass


## AWAIT hook: the menus exist, the title is not up yet.
func _menus_ready(_menus: Menus) -> void:
	# e.g. an Options button before Done, `run` a func (getting-started.md, 5.)
	# _menus.add_option({"id": "sample.hi", "label": "Hi", "run": _hi}, "done")
	pass


## A CALL notification, like _race_end: it changes nothing in the race.
func _race_start(_race: Dictionary) -> void:
	# e.g. a line in the log for each race: "[sample] DEFAULT in COUN"
	# log_info("%s in %s" % [_race["track"], _race["car"]])
	pass


func _game_quit() -> void:
	# e.g. a file in user://plugin_data/sample/ (temporary in a scripted launch)
	# var f := FileAccess.open(data_dir().path_join("last.txt"), FileAccess.WRITE)

	# if f != null:
	# 	f.store_string(Time.get_datetime_string_from_system())
	pass
