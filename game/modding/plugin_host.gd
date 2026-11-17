class_name PluginHost
extends RefCounted
## The plugins (not in the original): found, ordered and loaded by Game once the screen and the
## sound are up, before the menus are made. With none found, or none on, nothing here touches the
## game (vanilla). A scripted launch searches nowhere (Game: no plugins unless --plugins-dir=PATH).
##
## Where (discover): res://plugins/<folder>/plugin.cfg in the game's own pack (default plugins: the
## same loader, they can be switched off but not removed), then the folders Game gives: `plugins/`
## beside the executable, then user://plugins/ (search_dirs), or --plugins-dir's. In each: folders
## with a plugin.cfg, and .pck / .zip files, whose plugins sit under plugins/<folder>/ inside
## (res://plugins/<folder>/ once mounted). Godot mounts an archive at res:// itself, so its listing
## is read first (ZIPReader; a .pck's directory, format 2 or 3, unencrypted): an archive with a
## plugins/<folder>/ that is already there (the game's own or an earlier archive's) is not mounted
## at all, nor one that cannot be read or has no plugins/<folder>/plugin.cfg; it is listed as broken.
## Others are mounted with ProjectSettings.load_resource_pack without replacing any file, whether
## their plugins are on or off; only the plugins on run. The first plugin with an id wins; a
## plugin.cfg that cannot be read or has no valid id is broken and takes no id.
## Which run (load_enabled): those on in user://settings.cfg (GameSettings; a plugin found is on
## until switched off on the Plugins page), with a manifest for an API version from API_OLDEST to
## API_VERSION (PluginInfo) and their `depends` on and loaded; ordered so that each loads after its
## `depends` and `after`, and before its `before`, else in the order found. Plugins whose order goes
## round in a circle are skipped; one only ordered after such a plugin loads without that order (a
## warning says so), one that depends on it is skipped. Any other is skipped with a warning that
## says why (PluginInfo.skipped); a broken one always gets its warning.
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
## A .pck's first four bytes ("GDPC").
const PCK_MAGIC := 0x43504447

var game: Game
var settings: GameSettings
## Every plugin found, in the order found.
var found: Array[PluginInfo] = []
## The plugins running, in load order.
var loaded: Array[PluginInfo] = []
## Hook name -> [[order, sequence, Callable], ...].
var _hooks := {}
var _sequence := 0
## The folders of res://plugins/ there before any archive and those each archive brought: folder ->
## where from.
var _folder_source := {}


func _init(owner: Game, game_settings: GameSettings) -> void:
	game = owner
	settings = game_settings


## The folders searched besides the game's own pack.
static func search_dirs() -> PackedStringArray:
	return PackedStringArray([OS.get_executable_path().get_base_dir().path_join("plugins"), "user://plugins"])


## The plugins of the game's own pack, then those in `dirs` (search_dirs, or --plugins-dir's).
func discover(dirs: PackedStringArray) -> void:
	for folder in _folders(DEFAULT_DIR):
		_folder_source[folder] = "the game's own files"
		if FileAccess.file_exists(DEFAULT_DIR.path_join(folder).path_join("plugin.cfg")):
			_add(DEFAULT_DIR.path_join(folder).path_join("plugin.cfg"), DEFAULT_DIR.path_join(folder), true)
	for base in dirs:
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
		info.was_on = info.problem.is_empty() and settings.plugin_enabled(info.id)
		if not info.problem.is_empty():
			if info.id.is_empty() or settings.plugin_enabled(info.id):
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


## A .pck / .zip mounted when its plugins/<folder>/s are all new; its plugins found. Otherwise not
## mounted, and listed as broken.
func _mount(file: String) -> void:
	var listing: Variant = archive_files(file)
	if listing == null:
		found.append(PluginInfo.broken(file, "the archive could not be read"))
		return
	# folder -> it has a plugin.cfg
	var folders := {}
	for entry: String in listing as PackedStringArray:
		var parts := entry.trim_prefix("res://").trim_prefix("/").split("/")
		if parts.size() >= 3 and parts[0] == "plugins" and parts[1] != "":
			folders[parts[1]] = folders.get(parts[1], false) or (parts.size() == 3 and parts[2] == "plugin.cfg")
	var with_cfg: Array = folders.keys().filter(func(f: String) -> bool: return folders[f])
	if with_cfg.is_empty():
		found.append(PluginInfo.broken(file, "no plugins/<folder>/plugin.cfg in the archive"))
		return
	for folder in folders:
		if _folder_source.has(folder) or DirAccess.dir_exists_absolute(DEFAULT_DIR.path_join(folder)):
			var owner: String = _folder_source.get(folder, "another pack")
			found.append(PluginInfo.broken(file, "its folder plugins/%s/ is already there (from %s); not mounted" % [folder, owner]))
			return
	if not ProjectSettings.load_resource_pack(file, false):
		found.append(PluginInfo.broken(file, "the archive could not be mounted"))
		return
	for folder in folders:
		_folder_source[folder] = file
	with_cfg.sort()
	for folder in with_cfg:
		_add(DEFAULT_DIR.path_join(folder).path_join("plugin.cfg"), file, false)


## The paths in a .zip or .pck (as they mount under res://), or null when it cannot be read: a .pck
## of pack format 2 or 3 with its directory not encrypted.
static func archive_files(file: String) -> Variant:
	if file.get_extension().to_lower() == "zip":
		var zip := ZIPReader.new()
		if zip.open(file) != OK:
			return null
		var files := zip.get_files()
		zip.close()
		return files
	var f := FileAccess.open(file, FileAccess.READ)
	if f == null or f.get_length() < 32 or f.get_32() != PCK_MAGIC:
		return null
	var version := f.get_32()
	f.get_32()  # Godot's major, minor and patch version
	f.get_32()
	f.get_32()
	var pack_flags := f.get_32()
	f.get_64()  # the files' base
	if version == 3:
		f.seek(f.get_64())  # the directory
	elif version == 2:
		for i in 16:
			f.get_32()  # reserved
	else:
		return null
	if pack_flags & 1 != 0:
		return null  # an encrypted directory
	var count := f.get_32()
	var out := PackedStringArray()
	for i in count:
		var length := f.get_32()
		if f.eof_reached() or length > 4096 or f.get_position() + length > f.get_length():
			return null
		out.append(f.get_buffer(length).get_string_from_utf8())
		f.get_64()  # offset, size, md5, flags
		f.get_64()
		f.get_buffer(16)
		f.get_32()
	return null if f.eof_reached() else out


## The folders in `dir` (none when it is not there), sorted.
func _folders(dir: String) -> PackedStringArray:
	if not DirAccess.dir_exists_absolute(dir):
		return PackedStringArray()
	var out := DirAccess.get_directories_at(dir)
	out.sort()
	return out


func _find(id: String) -> PluginInfo:
	if id.is_empty():
		return null
	for info in found:
		if info.id == id:
			return info
	return null


## The pool's plugins, each after its depends and after (those in the pool) and before those it
## comes before; the order found among the rest. The plugins of a circle are skipped; the order
## against them is dropped for the others (a dependency's is _instantiate's to report).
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
	# placed, or skipped in a circle: no longer waited for
	var done := {}
	var left: Array = found.filter(func(i: PluginInfo) -> bool: return pool.has(i.id) and pool[i.id] == i)
	while not left.is_empty():
		var next: PluginInfo = null
		for info in left:
			if preds[info.id].keys().all(func(d: String) -> bool: return done.has(d)):
				next = info
				break
		if next != null:
			done[next.id] = true
			out.append(next)
			left.erase(next)
			continue
		# every plugin left waits on another left: those that wait on themselves go
		var waiting := {}
		for info in left:
			waiting[info.id] = true
		var circle: Array = left.filter(func(i: PluginInfo) -> bool: return preds[i.id].keys().any(func(d: String) -> bool: return waiting.has(d) and _reaches(preds, waiting, d, i.id)))
		if circle.is_empty():
			circle = left.duplicate()  # not reached: a plugin waits only on plugins left
		for info in circle:
			var members := PackedStringArray()
			for other in circle:
				if other != info and _reaches(preds, waiting, info.id, other.id) and _reaches(preds, waiting, other.id, info.id):
					members.append(other.id)
			_skip(info, "its load order (depends, after, before) goes round in a circle with %s" % ", ".join(members))
		for info in circle:
			done[info.id] = true
			left.erase(info)
		for info in left:
			for d in preds[info.id]:
				if circle.any(func(c: PluginInfo) -> bool: return c.id == d) and not d in info.depends:
					push_warning("Plugin %s (%s): loads without its order after %s, which is skipped (its load order goes round in a circle)." % [info.id, info.source, d])
	return out


## `to` is `from` or comes before it through the waiting plugins' preds.
func _reaches(preds: Dictionary, waiting: Dictionary, from: String, to: String) -> bool:
	var seen := {}
	var stack := [from]
	while not stack.is_empty():
		var id: String = stack.pop_back()
		if id == to:
			return true
		if seen.has(id):
			continue
		seen[id] = true
		for d in preds[id]:
			if waiting.has(d):
				stack.append(d)
	return false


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
	push_warning("Plugin %s (%s) not loaded: %s." % [info.name if info.id.is_empty() else info.id, info.source, why])
