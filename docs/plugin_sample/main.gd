extends StuntsPlugin
## An empty sample plugin: the entry script that plugin.cfg's `entry` names. PluginHost makes one
## object of it per launch when the plugin is on, before the menus are made. It never edits the game's
## files; it adds to the core's registries and joins its hooks (game/modding/stunts_plugin.gd).
## No flags or env vars.
##
## The parts:
##   extends StuntsPlugin  required; gives `host` (PluginHost), `info` (this plugin.cfg, PluginInfo),
##                         `game` (Game), path(), get_option() / set_option(), add_hook()
##   _plugin_loaded()      runs once, right after loading, in load order (dependencies first); the
##                         game's settings, sound and screen are up, the menus are not made yet
##   _menus_ready(menus)   the "menus_ready" hook: the menus exist, the title is not up yet; the place
##                         to add to Menus.screens, Menus.menu_buttons, Menus.options_buttons


func _plugin_loaded() -> void:
	# e.g. remember how often the game was started with this plugin on (user://settings.cfg)
	# set_option("starts", int(get_option("starts", 0)) + 1)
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
