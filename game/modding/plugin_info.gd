class_name PluginInfo
extends RefCounted
## One plugin found by PluginHost: its plugin.cfg and what became of it this
## launch (keys and rules in docs/plugins/plugin-cfg.md).

var id := ""
var name := ""
var version := ""
var api := 0
var entry := ""
## A script in its folder that tests the device at launch, on or off; "" for
## none (docs/plugins/lifecycle.md).
var device_check := ""
var layers := PackedStringArray()
var depends := PackedStringArray()
var after := PackedStringArray()
var before := PackedStringArray()
var requires := PackedStringArray()
var description := ""
var default_on := true
var data := PackedStringArray()
var data_below := PackedStringArray()
## [options] and settings.add's, in order: key, type, label, default (and
## choices, or min, max and step; "race" when given).
var options: Array[Dictionary] = []
## plugin.cfg's [options] alone; `options` goes back to it when switched off.
var manifest_options: Array[Dictionary] = []
## Why its game files make it a sim plugin whatever its layers (GameFiles: race
## data of a car, a driver or the pieces); "" when they do not.
var sim_reason := ""
## It added a track piece, so its options are race options by default.
var has_pieces := false
## plugin.cfg's folder (res://plugins/<folder> for default plugins, archives).
var dir := ""
## Where it came from: its folder, or the .pck / .zip it was in.
var source := ""
## Shipped in the game's own pack: it can be switched off but not removed.
var is_default := false
## Its default_on counts: one of the game's own, or found in the folder
## that --plugins-dir names. Every other plugin starts switched off.
var agreed := false
## Why it can never load (bad manifest, API version, taken id, unmounted
## archive); "" when it can.
var problem := ""
## Why it did not load this launch ("" when it did, or was off).
var skipped := ""
## Whether skipped is a dependency not loading, which loading it ends.
var waiting_on_dependency := false
## Why it failed or became unavailable (StuntsPlugin.fail, unavailable, or a
## device check's no); "" when not.
var failed := ""
## Its device check said no, or it called StuntsPlugin.unavailable: off the
## Plugins page and not loaded again until the next launch.
var unavailable := false
## On in the settings at start, or as last switched on the Plugins page.
var was_on := false
## Its entry script's object, kept when it fails (its registry entries still
## call it); null when not loaded and after PluginHost.shutdown.
var plugin: StuntsPlugin


const MAX_CFG_BYTES := 1 << 20
## Longest name, version, description, option label and choice kept, in
## characters, and most choices an option keeps.
const MAX_NAME := 64
const MAX_VERSION := 32
const MAX_DESCRIPTION := 2048
const MAX_LABEL := 64
const MAX_CHOICES := 256
## _whole's answer for a value that is no whole number in range.
const WHOLE_NONE := -(1 << 62)
## Largest magnitude a plugin.cfg whole number may have.
const WHOLE_LIMIT := 1 << 50
## WHOLE_LIMIT's digit count: longer text is out of range, and shorter text
## cannot overflow to_int.
const WHOLE_DIGITS := 16


## `v` as a whole number (a number or its text) of at most WHOLE_LIMIT in
## size, else `default`; never logs an error.
static func _whole(v: Variant, default: int) -> int:
	if v is String:
		var t := (v as String).strip_edges()
		if t.lstrip("+-").length() > WHOLE_DIGITS or not t.is_valid_int():
			return default
		v = t.to_int()
	elif v is float:
		if not is_finite(v) or absf(v) > WHOLE_LIMIT:
			return default
		v = int(v)
	if v is int and absi(v) <= WHOLE_LIMIT:
		return v
	return default


## Key `key` of plugin.cfg's [plugin] section in `cfg` (SidecarText's).
static func _plain(cfg: Variant, key: String, default: Variant) -> Variant:
	return SidecarText.value(cfg, "plugin", key, default)


## The manifest at `cfg_path`; problem says what is wrong with it.
static func read(cfg_path: String, from: String, default := false) -> PluginInfo:
	var info := PluginInfo.new()
	info.dir = cfg_path.get_base_dir()
	info.source = from
	info.is_default = default
	info.name = info.dir.get_file()
	var probe := FileAccess.open(cfg_path, FileAccess.READ)
	if probe != null and probe.get_length() > MAX_CFG_BYTES:
		info.problem = "plugin.cfg too big"
		return info
	var raw := probe.get_buffer(probe.get_length()) if probe != null else PackedByteArray()
	if raw.has(0):
		info.problem = "plugin.cfg holds a NUL byte"
		return info
	if not SidecarText.utf8_ok(raw):
		info.problem = "plugin.cfg is not UTF-8"
		return info
	probe = null
	var cfg: Variant = SidecarText.load_file(cfg_path, true)
	if cfg == null:
		info.problem = "plugin.cfg unreadable"
		return info
	var id := str(_plain(cfg, "id", "")).strip_edges()
	if id.is_empty() or not _valid_id(id):
		info.name = str(_plain(cfg, "name", info.name)).left(MAX_NAME)
		info.problem = "no valid id in plugin.cfg"
		return info
	info.id = id
	info.name = str(_plain(cfg, "name", info.id)).left(MAX_NAME)
	info.version = str(_plain(cfg, "version", "")).left(MAX_VERSION)
	info.entry = str(_plain(cfg, "entry", ""))
	info.device_check = str(_plain(cfg, "device_check", ""))
	info.description = str(_plain(cfg, "description", "")).left(MAX_DESCRIPTION)
	var on: Variant = _plain(cfg, "default_on", true)
	info.default_on = not (on is bool and not on)
	info.layers = _list(_plain(cfg, "layers", []))
	info.depends = _list(_plain(cfg, "depends", []))
	info.after = _list(_plain(cfg, "after", []))
	info.before = _list(_plain(cfg, "before", []))
	info.requires = _list(_plain(cfg, "requires", []))
	info.data = _list(_plain(cfg, "data", []))
	info.data_below = _list(_plain(cfg, "data_below", []))
	var opts: Variant = (cfg as Dictionary).get("options")
	if opts is Dictionary:
		for key: String in opts:
			var spec: Variant = opts[key]
			var why := info.add_option(key, spec if spec is Dictionary else {})
			if why != "":
				push_warning("Plugin %s: option %s in %s %s; left out." % [info.id, key, cfg_path, why])
	info.api = _whole(_plain(cfg, "api", 0), 0)
	if info.api < PluginHost.API_OLDEST or info.api > PluginHost.API_VERSION:
		info.problem = "made for plugin API %d, the game has %d" % [info.api, PluginHost.API_VERSION]
	elif info.entry.is_empty() or info.entry.get_extension() != "gd":
		info.problem = "no entry script (.gd) in plugin.cfg"
	elif not info.device_check.is_empty() and info.device_check.get_extension() != "gd":
		info.problem = "its device_check in plugin.cfg is not a .gd script"
	elif _clean_folders(info.data) == null or _clean_folders(info.data_below) == null:
		info.problem = "a data folder in plugin.cfg is not a plain relative path"
	else:
		info.data = _clean_folders(info.data)
		info.data_below = _clean_folders(info.data_below)
		var missing := Array(info.requires).filter(func(f: String) -> bool: return not PluginHost.FEATURES.has(f))
		if not missing.is_empty():
			info.problem = "needs %s, which the game does not have" % ", ".join(PackedStringArray(missing))
	for layer in info.layers:
		if not layer in PluginHost.LAYERS:
			push_warning("Plugin %s: unknown layer \"%s\" in %s." % [info.id, layer, cfg_path])
	info.manifest_options = info.options.duplicate(true)
	return info


## The fields read() sets from plugin.cfg, which refresh() copies.
const MANIFEST_FIELDS := ["name", "version", "api", "entry", "device_check", "layers", "depends", "after", "before", "requires", "description", "default_on", "data", "data_below", "options", "manifest_options", "problem"]


## plugin.cfg read again before switching on, only while not loaded; a changed
## id is a problem until the next start.
func refresh() -> void:
	if plugin != null or id.is_empty():
		return
	var again := PluginInfo.read(dir.path_join("plugin.cfg"), source, is_default)
	if again.id != id:
		problem = "its id changed to %s (restart the game)" % again.id if again.problem.is_empty() else again.problem
		return
	for field in MANIFEST_FIELDS:
		set(field, again.get(field))


## What a launch gave it, cleared once it is switched off; unavailable stays.
func reset_runtime() -> void:
	failed = ""
	skipped = ""
	waiting_on_dependency = false
	sim_reason = ""
	has_pieces = false
	options = manifest_options.duplicate(true)


## A never-loaded entry for archive `from`, with problem `why`.
static func broken(from: String, why: String) -> PluginInfo:
	var info := PluginInfo.new()
	info.source = from
	info.name = from.get_file()
	info.problem = why
	return info


## Option `key` from `spec`, normalised; a key declared again is replaced.
## Returns why it cannot be ("" when added).
func add_option(key: String, spec: Dictionary) -> String:
	if key.strip_edges().is_empty():
		return "has no key"
	var type := str(spec.get("type", ""))
	var out := {"key": key, "type": type, "label": str(spec.get("label", key)).left(MAX_LABEL)}
	match type:
		"bool":
			var d: Variant = spec.get("default", false)
			if not (d is bool or d is int):
				return "default must be true or false"
			out["default"] = bool(d)
		"choice":
			var choices := _list(spec.get("choices", []))
			if choices.size() > MAX_CHOICES:
				choices.resize(MAX_CHOICES)
			for choice in choices:
				if choice.length() > MAX_LABEL:
					return "has a choice over %d characters" % MAX_LABEL
			if choices.is_empty():
				return "has no choices"
			out["choices"] = choices
			var d := str(spec.get("default", choices[0]))
			out["default"] = d if d in choices else choices[0]
		"int":
			var lo := _whole(spec.get("min"), WHOLE_NONE)
			var hi := _whole(spec.get("max"), WHOLE_NONE)
			if lo == WHOLE_NONE or hi == WHOLE_NONE or hi < lo:
				return "needs a min and a max (min <= max)"
			var step := _whole(spec.get("step", 1), WHOLE_NONE)
			if step == WHOLE_NONE:
				return "step must be a whole number"
			out["min"] = lo
			out["max"] = hi
			out["step"] = maxi(1, step)
			out["default"] = clampi(_whole(spec.get("default", lo), lo), lo, hi)
		_:
			return "has no type bool, choice or int"
	if spec.has("race"):
		if not (spec["race"] is bool or spec["race"] is int):
			return "race must be true or false"
		out["race"] = bool(spec["race"])
	for i in options.size():
		if options[i]["key"] == key:
			options[i] = out
			return ""
	options.append(out)
	return ""


## Takes out option `key`.
func remove_option(key: String) -> void:
	options = options.filter(func(spec: Dictionary) -> bool: return spec["key"] != key)


## Option `key`'s declaration, {} when it has none.
func option_spec(key: String) -> Dictionary:
	for spec in options:
		if spec["key"] == key:
			return spec
	return {}


## Option `spec` changes the race: its "race", else whether the plugin counts
## for replays (sim or track layer, sim_reason, pieces).
func affects_race(spec: Dictionary) -> bool:
	if spec.has("race"):
		return bool(spec["race"])
	return PluginHost.changes_races(self)


## The options that change the race (affects_race), in order.
func race_options() -> Array[Dictionary]:
	var out: Array[Dictionary] = []
	for spec in options:
		if affects_race(spec):
			out.append(spec)
	return out


## `v` has the right type for `spec` and is one of its choices or in range.
static func takes_value(spec: Dictionary, v: Variant) -> bool:
	match str(spec.get("type", "")):
		"bool":
			return v is bool
		"choice":
			return v is String and v in spec["choices"]
		"int":
			return v is int and int(v) >= int(spec["min"]) and int(v) <= int(spec["max"])
	return false


## `v` if `spec` takes it, a number clamped for an int, else the default.
static func fit_value(spec: Dictionary, v: Variant) -> Variant:
	if str(spec.get("type", "")) == "int" and (v is int or v is float):
		return clampi(int(v), int(spec["min"]), int(spec["max"]))
	return v if takes_value(spec, v) else spec.get("default")


## Folders written plainly ("." is the plugin folder), or null when one is
## empty, climbs above it, has a scheme or backslash, or starts at "/".
static func _clean_folders(folders: PackedStringArray) -> Variant:
	var out := PackedStringArray()
	for f in folders:
		if f.is_empty() or f.contains("\\") or f.contains(":") or f.begins_with("/"):
			return null
		var plain := f.rstrip("/").simplify_path().rstrip("/")
		if plain.is_empty():
			plain = "."
		if plain.split("/")[0] == "..":
			return null
		out.append(plain)
	return out


## The entry script's path.
func entry_path() -> String:
	return dir.path_join(entry)


## The device check script's path.
func device_check_path() -> String:
	return dir.path_join(device_check)


## "name version" as the Plugins page shows it.
func title() -> String:
	return name if version.is_empty() else "%s %s" % [name, version]


static func _list(v: Variant) -> PackedStringArray:
	var out := PackedStringArray()
	if v is String:
		for part in (v as String).split(",", false):
			if not part.strip_edges().is_empty():
				out.append(part.strip_edges())
	elif v is Array or v is PackedStringArray:
		for part in v:
			out.append(str(part))
	return out


## Starting with a letter or digit keeps "." and ".." out, which would put
## data_dir outside plugin_data/.
static func _valid_id(s: String) -> bool:
	if s.is_empty() or not (s[0] >= "a" and s[0] <= "z" or s[0] >= "A" and s[0] <= "Z" or s[0] >= "0" and s[0] <= "9"):
		return false
	for c in s:
		if not (c == "_" or c == "-" or c == "." or (c >= "a" and c <= "z") or (c >= "A" and c <= "Z") or (c >= "0" and c <= "9")):
			return false
	return true
