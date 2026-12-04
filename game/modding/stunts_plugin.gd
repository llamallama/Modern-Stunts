class_name StuntsPlugin
extends RefCounted
## The base of every plugin's entry script: a plain object made each time the
## plugin is switched on, with no node of its own (docs/plugins/ and hooks.md).

const FilesApi := preload("api/files_api.gd")
const SettingsApi := preload("api/settings_api.gd")
const GameFilesApi := preload("api/game_files_api.gd")
const ViewsApi := preload("api/views_api.gd")
const SoundApi := preload("api/sound_api.gd")
const InputApi := preload("api/input_api.gd")
const RaceApi := preload("api/race_api.gd")
const MenusApi := preload("api/menus_api.gd")
const InputFeedApi := preload("api/input_feed_api.gd")
const SimView := preload("api/sim_view.gd")
const SimApi := preload("api/sim_api.gd")
const SimCar := preload("api/sim_car.gd")
const RaceViewApi := preload("api/race_view_api.gd")

## The seven groups, set before _plugin_loaded. Assigning one warns and keeps
## the group.
var files: FilesApi:
	get:
		return _api_groups.get("files")
	set(_value):
		_keep_group("files")
var settings: SettingsApi:
	get:
		return _api_groups.get("settings")
	set(_value):
		_keep_group("settings")
var game_files: GameFilesApi:
	get:
		return _api_groups.get("game_files")
	set(_value):
		_keep_group("game_files")
var views: ViewsApi:
	get:
		return _api_groups.get("views")
	set(_value):
		_keep_group("views")
var sound: SoundApi:
	get:
		return _api_groups.get("sound")
	set(_value):
		_keep_group("sound")
var input: InputApi:
	get:
		return _api_groups.get("input")
	set(_value):
		_keep_group("input")
var race: RaceApi:
	get:
		return _api_groups.get("race")
	set(_value):
		_keep_group("race")

## The owner record the host gives at switch-on. Release() ends the plugin.
var _record: PluginRecord
var _api_groups := {}


## Called once the groups are set. Check your files here.
func _plugin_loaded() -> void:
	pass


## Called at switch-off, while the groups still work. Save here.
func _plugin_unloading() -> void:
	pass


## Takes this plugin out as fail does, for a device it does not suit, until
## the next launch. Only the log shows `why`; the Plugins page leaves it out.
func unavailable(why: String) -> void:
	if _switched_off("unavailable"):
		return
	_record.host.make_unavailable(_record.info, why)


## This plugin's id from plugin.cfg.
func own_id() -> String:
	return _record.info.id if _record != null else ""


## Takes this plugin out. The Plugins page shows `why`.
func fail(why: String) -> void:
	if _switched_off("fail"):
		return
	_record.host.fail(_record.info, why)


## Writes `text` to the log after "[<id>] ".
func log_info(text: String) -> void:
	print(_tagged(text))


## Writes `text` to the log as a warning, after "[<id>] ".
func log_warning(text: String) -> void:
	push_warning(_tagged(text))


## Writes `text` to the log as an error, after "[<id>] ".
func log_error(text: String) -> void:
	push_error(_tagged(text))


## True when the game offers feature `feature_name` (features.md).
func has_feature(feature_name: String) -> bool:
	if _switched_off("has_feature"):
		return false
	return PluginHost.FEATURES.has(feature_name)


## True when plugin `plugin_id` is loaded and not failed, at `version` if given.
func has_plugin(plugin_id: String, version := "") -> bool:
	if _switched_off("has_plugin"):
		return false
	return _record.host.running(plugin_id, version)


## Publishes `object` as service `service_id`. False when the id is taken.
func provide(service_id: String, object: Object) -> bool:
	if _switched_off("provide"):
		return false
	if not _record.host.provide(service_id, object, own_id()):
		return _refuse("provide", "service %s is taken" % service_id)
	return true


## Another plugin's service `service_id`. Null when none provides it (no
## warning).
func service(service_id: String) -> Object:
	if _switched_off("service"):
		return null
	return _record.host.service(service_id)


## Joins hook `hook_name` at `order`, or reorders the plugin's hook method.
## False for an unknown hook, a repeat, or a race hook or sim_event in a race.
func add_hook(hook_name: String, fn: Callable, order: int) -> bool:
	if _switched_off("add_hook"):
		return false
	var host := _record.host
	var why := host.hook_problem(hook_name)
	if why != "":
		return _refuse("add_hook", why)
	if host.has_joined(hook_name, fn):
		if fn != Callable(self, "_" + hook_name):
			return _refuse("add_hook", "this callable has joined %s already" % hook_name)
		host.remove_hook(hook_name, fn)
	return host.add_hook(hook_name, fn, order, own_id())


## Leaves hook `hook_name`. False when `fn` had not joined it, or for a race
## hook or sim_event during a race.
func remove_hook(hook_name: String, fn: Callable) -> bool:
	if _switched_off("remove_hook"):
		return false
	var host := _record.host
	var why := host.hook_problem(hook_name)
	if why == "" and not host.has_joined(hook_name, fn):
		why = "this callable has not joined %s" % hook_name
	if why != "":
		return _refuse("remove_hook", why)
	host.remove_hook(hook_name, fn)
	return true


## Called by the host at switch-on, before _plugin_loaded.
func _start(record: PluginRecord) -> void:
	_record = record
	_api_groups = {"files": FilesApi.new(record), "settings": SettingsApi.new(record),
		"game_files": GameFilesApi.new(record), "views": ViewsApi.new(record), "sound": SoundApi.new(record),
		"input": InputApi.new(record), "race": RaceApi.new(record)}


func _keep_group(group_name: String) -> void:
	_refuse(group_name, "a group cannot be replaced")


## True, with a warning, when a call comes after switch-off or a failure, from
## a timer or signal left behind. Such a call does nothing.
func _switched_off(call_name: String) -> bool:
	if _record != null and _record.live():
		return false
	log_warning("%s: called after the plugin was switched off" % call_name)
	return true


## Logs "[<id>] <call>: <why>" and returns false, the failure value.
func _refuse(call_name: String, why: String) -> bool:
	log_warning("%s: %s" % [call_name, why])
	return false


func _tagged(text: String) -> String:
	return PluginHost.tag(own_id()) + text
