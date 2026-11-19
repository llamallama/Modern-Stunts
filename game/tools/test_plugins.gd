extends HeadlessTool
## Plugin switch check: the game's own plugins (res://plugins/: analog_steering, boost, quiet_intro, updated_2d, wide_dash) found and
## loaded as a launch loads them, on a Game that is not in the tree (no screen, no sound, no menus; its
## InputRouter is), then each switched off, on and off again with PluginHost.switch. After each switch
## off nothing that a plugin registers may still hold it: no entry with its id or a callable or reference
## to its object in the host's hooks and services, the sim and track registries, the menu changes, the
## game's views, sounds and input, CarPaint and GameFiles; and it is out of `loaded`. Each plugin must
## also be found there while on (the search itself works). Settings stay in memory. Exit 1 on any
## leftover, 2 when a plugin does not load.

## Objects the search does not go into: they name plugins by id by design, or lead back to the roots.
var _skip: Array = [GameSettings, PluginInfo, PluginHost, Game]

var _game: Game
var _host: PluginHost
var _bad := 0


func _init() -> void:
	_run.call_deferred()


func _run() -> void:
	_game = Game.new()
	_game.settings.path = ""
	_game.input = InputRouter.new(_game.settings)
	root.add_child(_game.input)
	_game.sounds.game = _game
	ViewRegistry.current = _game.views
	_host = PluginHost.new(_game, _game.settings)
	_game.plugins = _host
	_host.use_temp_data()
	_host.discover(PackedStringArray())
	_host.load_enabled()
	_game.input.host = _host
	if _host.found.is_empty():
		print("no plugins in res://plugins/")
		finish(2)
		return
	for info in _host.found:
		if info.plugin != null:
			_check_on(info, "loaded at launch")
			await _off(info)
		await _host.switch(info, true)
		if info.plugin == null or not info.failed.is_empty():
			print("%s: does not load (%s)" % [info.id, info.failed if info.failed != "" else info.skipped])
			finish(2)
			return
		_check_on(info, "switched on")
		await _off(info)
	print("%d plugins, %d leftovers" % [_host.found.size(), _bad])
	finish(1 if _bad else 0)


func _check_on(info: PluginInfo, when: String) -> void:
	var places := _holders(info.id, info.plugin)
	print("%s %s: in %d places" % [info.id, when, places.size()])
	if places.is_empty():
		print("FAIL %s: found nowhere while on, so the search cannot see it" % info.id)
		_bad += 1


func _off(info: PluginInfo) -> void:
	var plugin := info.plugin
	await _host.switch(info, false)
	var places := _holders(info.id, plugin)
	if info in _host.loaded:
		places.append("PluginHost.loaded")
	if info.plugin != null:
		places.append("PluginInfo.plugin")
	print("%s switched off: %s" % [info.id, "clean" if places.is_empty() else "still in " + ", ".join(places)])
	if not places.is_empty():
		_bad += 1


## Where plugin `id` (or its `plugin` object) is still held.
func _holders(id: String, plugin: Object) -> PackedStringArray:
	var out := PackedStringArray()
	var roots := {"hooks": _host._hooks, "services": _host._services, "sim": _host.sim, "track": _host.track,
			"menu_changes": _host.menu_changes, "views": _game.views, "sounds": _game.sounds, "input": _game.input,
			"CarPaint.color_owners": CarPaint.color_owners, "GameFiles._above": GameFiles._above,
			"GameFiles._below": GameFiles._below, "GameFiles._memory": GameFiles._memory}
	var seen := {}
	for name: String in roots:
		_find(roots[name], id, plugin, name, seen, out, 0)
	return out


func _find(v: Variant, id: String, plugin: Object, path: String, seen: Dictionary, out: PackedStringArray, depth: int) -> void:
	if depth > 8 or out.size() >= 20:
		return
	match typeof(v):
		TYPE_STRING, TYPE_STRING_NAME:
			if str(v) == id:
				out.append(path)
		TYPE_CALLABLE:
			var c: Callable = v
			if c.is_valid() and c.get_object() == plugin:
				out.append(path + " (callable)")
		TYPE_ARRAY:
			var a: Array = v
			for i in a.size():
				_find(a[i], id, plugin, "%s[%d]" % [path, i], seen, out, depth + 1)
		TYPE_DICTIONARY:
			var d: Dictionary = v
			for k: Variant in d:
				_find(k, id, plugin, "%s key %s" % [path, str(k)], seen, out, depth + 1)
				_find(d[k], id, plugin, "%s[%s]" % [path, str(k)], seen, out, depth + 1)
		TYPE_OBJECT:
			var o: Object = v
			if o == null or not is_instance_valid(o):
				return
			if o == plugin:
				out.append(path + " (the plugin)")
				return
			if seen.has(o.get_instance_id()) or _skip.any(func(c: Variant) -> bool: return is_instance_of(o, c)):
				return
			seen[o.get_instance_id()] = true
			for p: Dictionary in o.get_property_list():
				if p["usage"] & PROPERTY_USAGE_SCRIPT_VARIABLE:
					_find(o.get(p["name"]), id, plugin, "%s.%s" % [path, p["name"]], seen, out, depth + 1)
