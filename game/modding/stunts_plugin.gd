class_name StuntsPlugin
extends RefCounted
## The base of every plugin's entry script (plugin.cfg's `entry`, see PluginInfo). PluginHost makes
## one object of it per launch when the plugin is on, in load order (dependencies first), once the
## screen and the sound are up and before the menus are made. A plugin never edits the game's files: it adds to or replaces entries of the
## core's registries (tables such as Menus.screens, Menus.menu_buttons, Menus.options_buttons) and
## joins its hooks.
##
## Hooks: a method named "_" + a hook's name (PluginHost.HOOKS) joins that hook at order 0; add_hook
## joins with another order or callable. Each hook runs its callables by order, then load order.
##   _plugin_loaded()        right after the object is made: host, info, options and game are there,
##                           with game.settings, game.sound (and its menu screen) up; no Menus yet
##   _menus_ready(menus)     the menus made, before the title: their registries and config

## The plugin host (PluginHost): the other plugins (host.loaded), add_hook, any_sim_plugin_on.
var host: PluginHost
## This plugin's manifest (PluginInfo): id, name, version, dir ...
var info: PluginInfo
## The program (Game): its sound, settings and plugins.
var game: Game


func _plugin_loaded() -> void:
	pass


func _menus_ready(_menus: Menus) -> void:
	pass


## A file of this plugin by its path relative to plugin.cfg's folder.
func path(relative: String) -> String:
	return info.dir.path_join(relative)


## This plugin's option `key` from user://settings.cfg ([plugin.<id>]), else `default`.
func get_option(key: String, default: Variant = null) -> Variant:
	return game.settings.plugin_option(info.id, key, default)


## This plugin's option `key` set and saved.
func set_option(key: String, value: Variant) -> void:
	game.settings.set_plugin_option(info.id, key, value)


## Joins hook `hook_name` with `fn` at `order` (lower runs first).
func add_hook(hook_name: String, fn: Callable, order := 0) -> void:
	host.add_hook(hook_name, fn, order)
