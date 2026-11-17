class_name PluginHost
extends RefCounted
## The plugins (not in the original): found, ordered and loaded by Game before the first screen.
## With none found, or none on, nothing here touches the game (vanilla).
##
## Where (discover): res://plugins/<folder>/plugin.cfg in the game's own pack (default plugins: the
## same loader, they can be switched off but not removed), then `plugins/` beside the executable,
## then user://plugins/. In each of the last two: folders with a plugin.cfg, and .pck / .zip files,
## mounted with ProjectSettings.load_resource_pack without replacing any file, whose plugins sit
## under plugins/<folder>/ inside (res://plugins/<folder>/ once mounted). The first plugin with an
## id wins. Archives are mounted whether their plugins are on or off (a .pck cannot be read
## otherwise); only the plugins on run.
## Which run (load_enabled): those on in user://settings.cfg (GameSettings; a plugin found is on
## until switched off on the Plugins page), with a manifest for an API version from API_OLDEST to
## API_VERSION (PluginInfo) and their `depends` on and loaded; ordered so that each loads after its
## `depends` and `after`, and before its `before`, else in the order found. Any other is skipped with
## a warning that says why (PluginInfo.skipped).
## Hooks (HOOKS, add_hook, run_hook): named, ordered lists of callables the core runs at fixed
## points; a plugin's "_<hook>" method joins at order 0.

## The plugin API this game offers; a plugin's manifest names the one it was written for.
const API_VERSION := 1
## The oldest plugin API this game still runs.
const API_OLDEST := 1
## What a plugin may touch (plugin.cfg's layers).
const LAYERS := ["input", "menu", "data", "view", "sound", "sim", "track"]
## The hooks the core runs: menus_ready(menus: Menus), after the menus are made, before the title.
const HOOKS := ["menus_ready"]
const DEFAULT_DIR := "res://plugins"

var game: Game
var settings: GameSettings
## Every plugin found, in the order found.
var found: Array[PluginInfo] = []
## The plugins running, in load order.
var loaded: Array[PluginInfo] = []
## Hook name -> [[order, sequence, Callable], ...].
var _hooks := {}
var _sequence := 0


func _init(owner: Game, game_settings: GameSettings) -> void:
	game = owner
	settings = game_settings


## The folders searched besides the game's own pack.
static func search_dirs() -> PackedStringArray:
	return PackedStringArray([OS.get_executable_path().get_base_dir().path_join("plugins"), "user://plugins"])


func discover() -> void:
	for folder in _folders(DEFAULT_DIR):
		if FileAccess.file_exists(DEFAULT_DIR.path_join(folder).path_join("plugin.cfg")):
			_add(DEFAULT_DIR.path_join(folder).path_join("plugin.cfg"), DEFAULT_DIR.path_join(folder), true)
	for base in search_dirs():
		for folder in _folders(base):
			if FileAccess.file_exists(base.path_join(folder).path_join("plugin.cfg")):
				_add(base.path_join(folder).path_join("plugin.cfg"), base.path_join(folder), false)
		if not DirAccess.dir_exists_absolute(base):
			continue
		var archives := Array(DirAccess.get_files_at(base)).filter(func(f: String) -> bool: return f.get_extension().to_lower() in ["pck", "zip"])
		archives.sort()
		for file in archives:
			_mount(base.path_join(file))


## Loads the plugins that are on, in order.
func load_enabled() -> void:
	var pool := {}
	for info in found:
		info.was_on = settings.plugin_enabled(info.id) and info.problem.is_empty()
		if not info.problem.is_empty():
			if settings.plugin_enabled(info.id):
				_skip(info, info.problem)
			else:
				info.skipped = info.problem
		elif info.was_on:
			pool[info.id] = info
	# without their dependencies, until none is left out
	var changed := true
	while changed:
		changed = false
		for id in pool.keys():
			var info: PluginInfo = pool[id]
			for dep in info.depends:
				if not pool.has(dep):
					_skip(info, "needs plugin %s, %s" % [dep, "which is not loading" if _find(dep) != null else "which is not there"])
					pool.erase(id)
					changed = true
					break
	for info in _ordered(pool):
		_instantiate(info)
	if not loaded.is_empty():
		var titles := PackedStringArray()
		for info in loaded:
			titles.append(info.title())
		print("Plugins: ", ", ".join(titles))


## A plugin with the "sim" layer is running (the race is not vanilla: no high scores).
func any_sim_plugin_on() -> bool:
	for info in loaded:
		if "sim" in info.layers:
			return true
	return false


## Switches plugin `id` on or off for the next start (user://settings.cfg).
func set_enabled(id: String, on: bool) -> void:
	settings.set_plugin_enabled(id, on)


func is_enabled(id: String) -> bool:
	return settings.plugin_enabled(id)


## Joins hook `hook_name` with `fn` at `order` (lower first; equal orders in the order joined).
func add_hook(hook_name: String, fn: Callable, order := 0) -> void:
	if not _hooks.has(hook_name):
		_hooks[hook_name] = []
	_hooks[hook_name].append([order, _sequence, fn])
	_sequence += 1
	_hooks[hook_name].sort_custom(func(a: Array, b: Array) -> bool: return a[0] < b[0] or (a[0] == b[0] and a[1] < b[1]))


## Runs hook `hook_name`'s callables with `args`, each awaited.
func run_hook(hook_name: String, args := []) -> void:
	for entry in _hooks.get(hook_name, []):
		var fn: Callable = entry[2]
		if fn.is_valid():
			await fn.callv(args)


func _add(cfg_path: String, from: String, default: bool) -> void:
	var info := PluginInfo.read(cfg_path, from, default)
	var other := _find(info.id)
	if other != null and info.problem.is_empty():
		info.problem = "the id %s is taken by %s" % [info.id, other.source]
	found.append(info)


## A .pck / .zip mounted; the plugin folders it added to res://plugins/ found.
func _mount(file: String) -> void:
	var before := _folders(DEFAULT_DIR)
	if not ProjectSettings.load_resource_pack(file, false):
		push_warning("Plugin archive %s could not be mounted." % file)
		return
	var added := 0
	for folder in _folders(DEFAULT_DIR):
		if not folder in before and FileAccess.file_exists(DEFAULT_DIR.path_join(folder).path_join("plugin.cfg")):
			_add(DEFAULT_DIR.path_join(folder).path_join("plugin.cfg"), file, false)
			added += 1
	if added == 0:
		push_warning("Plugin archive %s: no new plugins/<folder>/plugin.cfg in it (or its folder is taken)." % file)


## The folders in `dir` (none when it is not there), sorted.
func _folders(dir: String) -> PackedStringArray:
	if not DirAccess.dir_exists_absolute(dir):
		return PackedStringArray()
	var out := DirAccess.get_directories_at(dir)
	out.sort()
	return out


func _find(id: String) -> PluginInfo:
	for info in found:
		if info.id == id:
			return info
	return null


## The pool's plugins, each after its depends and after (those in the pool) and before those it
## comes before; the order found among the rest. A cycle's plugins are skipped.
func _ordered(pool: Dictionary) -> Array[PluginInfo]:
	var preds := {}
	for id in pool:
		preds[id] = {}
	for id in pool:
		var info: PluginInfo = pool[id]
		for dep in info.depends + info.after:
			if pool.has(dep) and dep != id:
				preds[id][dep] = true
		for next in info.before:
			if pool.has(next) and next != id:
				preds[next][id] = true
	var out: Array[PluginInfo] = []
	var placed := {}
	var left: Array = found.filter(func(i: PluginInfo) -> bool: return pool.has(i.id) and pool[i.id] == i)
	while not left.is_empty():
		var next: PluginInfo = null
		for info in left:
			if preds[info.id].keys().all(func(d: String) -> bool: return placed.has(d)):
				next = info
				break
		if next == null:
			for info in left:
				_skip(info, "its load order (depends, after, before) goes round in a circle")
			break
		placed[next.id] = true
		out.append(next)
		left.erase(next)
	return out


func _instantiate(info: PluginInfo) -> void:
	for dep in info.depends:
		var d := _find(dep)
		if d == null or d.plugin == null:
			_skip(info, "needs plugin %s, which did not load" % dep)
			return
	if not FileAccess.file_exists(info.entry_path()):
		_skip(info, "its entry script %s is not there" % info.entry_path())
		return
	var script := load(info.entry_path()) as GDScript
	if script == null or not script.can_instantiate():
		_skip(info, "its entry script %s did not compile (see the error above)" % info.entry_path())
		return
	var object: Variant = script.new()
	if not (object is StuntsPlugin):
		if object is Object and not (object is RefCounted):
			(object as Object).free()
		_skip(info, "its entry script %s does not extend StuntsPlugin" % info.entry_path())
		return
	var plugin: StuntsPlugin = object
	plugin.host = self
	plugin.info = info
	plugin.game = game
	info.plugin = plugin
	loaded.append(info)
	plugin._plugin_loaded()
	for hook in HOOKS:
		add_hook(hook, Callable(plugin, "_" + hook))


func _skip(info: PluginInfo, why: String) -> void:
	info.skipped = why
	push_warning("Plugin %s (%s) not loaded: %s." % [info.id, info.source, why])
