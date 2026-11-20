class_name PluginInfo
extends RefCounted
## One plugin found by PluginHost: its manifest, plugin.cfg (a ConfigFile, section [plugin]), and
## what became of it this launch.
##   id       required: letters, digits, "_", "-" and ".", starting with a letter or digit; unique among the plugins found
##   name     shown on the Plugins page (default: the id)
##   version  any text (default "")
##   api      required: the plugin API version it was written for (PluginHost.API_VERSION)
##   entry    required: its script, relative to the folder of plugin.cfg; it extends StuntsPlugin
##   layers   what it touches, from PluginHost.LAYERS: input, menu, data, view, sound, sim, track;
##            advisory labels, not enforced: recording (which plugins a replay needs) and the
##            high-score rule (a race with a "sim" plugin on never enters the high score tables) go
##            by them; a sim plugin's hooks stay deterministic and run at the fixed 20 Hz tick
##   requires features it needs, from PluginHost.FEATURES (such as "assets"); it does not load in a
##            game without one, whatever its api
##   depends  ids of plugins it needs; it loads after them, and not at all without them
##   after, before  ids it loads after or before when those are on (load order only)
##   description  one line about it (default "")
##   default_on   false: a plugin found stays off until switched on on the Plugins page (default true)
##   takes_over   settings of an older plugin it takes over once, found on or off (PluginHost):
##            {"<old plugin id>": {"<old key>": "<its option>" or "on"}}; "on" switches it on when the
##            old value was true; a value it has already is kept; the old keys are then forgotten
##   data     folders (relative to plugin.cfg's) of game files it puts above the original's
##            (GameFiles: a file stands in for the game folder's of that name, a folder named after
##            a resource file holds single chunks of it); data_below: folders below the original's,
##            which only give what the game folder lacks
## Section [options]: the plugin's settings, shown on its settings screen (PluginSettings, from the
## Plugins page) and kept in user://settings.cfg (StuntsPlugin.get_option / set_option), in the
## order written: key = {"type": ..., "label": ..., "default": ...} with type
##   "bool"    default true or false
##   "choice"  "choices": ["Low", "High"]; default one of them (else the first); kept as the text
##   "int"     "min", "max" (integers), "step" (default 1); default in the range (else min)
## label defaults to the key. StuntsPlugin.declare_option adds one from code.
## "race" (bool): the option changes the race, so a replay's sidecar records its value and plays
## with it (PluginHost.race_option_values; a track's .TRX records those of its pieces' plugins);
## without it, every option of a plugin that counts for replays (layers sim or track, or a
## sim_reason) or adds track pieces (has_pieces) does (affects_race). Keys are no option: a plugin
## adds an action (InputRouter.add_action), bound on the Options menu's Controls pages (ControlsMenu).
## Lists are ConfigFile arrays (["a", "b"]) or one comma-separated string; api may be a number or
## a string of one ("1").
## A plugin.cfg that cannot be read or has no valid id is broken: its id is "" (it takes no id), its
## name the folder's, and problem says why. So is an archive PluginHost would not mount (broken()).

var id := ""
var name := ""
var version := ""
var api := 0
var entry := ""
var layers := PackedStringArray()
var depends := PackedStringArray()
var after := PackedStringArray()
var before := PackedStringArray()
var requires := PackedStringArray()
var description := ""
var default_on := true
var data := PackedStringArray()
var data_below := PackedStringArray()
## plugin.cfg's takes_over: old plugin id -> {old key: option or "on"}.
var takes_over := {}
## The settings it declares (plugin.cfg's [options], declare_option), in order: each with key,
## type, label, default (and choices, or min, max and step).
var options: Array[Dictionary] = []
## plugin.cfg's [options] alone, which options goes back to when the plugin is switched off.
var manifest_options: Array[Dictionary] = []
## Why its game files make it a sim plugin whatever its layers say (GameFiles: they change a car's,
## a driver's or the track pieces' race data); "" when they do not.
var sim_reason := ""
## It added a track piece (TrackRegistry.add_piece): its options change the race by default, as a
## sim plugin's do (affects_race).
var has_pieces := false
## The folder of plugin.cfg (res://plugins/<folder> for default plugins and archives).
var dir := ""
## Where it came from: its folder, or the .pck / .zip it was in.
var source := ""
## Shipped in the game's own pack (res://plugins/): it can be switched off but not removed.
var is_default := false
## Why it can never load (a bad manifest, another API version, a taken id, an archive not mounted);
## "" when it can.
var problem := ""
## Why it did not load this launch ("" when it did, or was off).
var skipped := ""
## Why it took itself out after loading (StuntsPlugin.fail: missing assets ...); "" when it did not.
var failed := ""
## On in the settings when the game started, or when last switched (the Plugins page).
var was_on := false
## Its entry script's object once made, kept when it fails (its registry entries still call it);
## null when it did not load, and after PluginHost.shutdown.
var plugin: StuntsPlugin


## The manifest at `cfg_path`; problem says what is wrong with it.
static func read(cfg_path: String, from: String, default := false) -> PluginInfo:
	var info := PluginInfo.new()
	info.dir = cfg_path.get_base_dir()
	info.source = from
	info.is_default = default
	info.name = info.dir.get_file()
	var cfg := ConfigFile.new()
	var err := cfg.load(cfg_path)
	if err != OK:
		info.problem = "plugin.cfg unreadable (error %d)" % err
		return info
	var id := str(cfg.get_value("plugin", "id", "")).strip_edges()
	if id.is_empty() or not _valid_id(id):
		info.name = str(cfg.get_value("plugin", "name", info.name))
		info.problem = "no valid id in plugin.cfg"
		return info
	info.id = id
	info.name = str(cfg.get_value("plugin", "name", info.id))
	info.version = str(cfg.get_value("plugin", "version", ""))
	info.entry = str(cfg.get_value("plugin", "entry", ""))
	info.description = str(cfg.get_value("plugin", "description", ""))
	info.default_on = cfg.get_value("plugin", "default_on", true) != false
	info.layers = _list(cfg.get_value("plugin", "layers", []))
	info.depends = _list(cfg.get_value("plugin", "depends", []))
	info.after = _list(cfg.get_value("plugin", "after", []))
	info.before = _list(cfg.get_value("plugin", "before", []))
	info.requires = _list(cfg.get_value("plugin", "requires", []))
	info.data = _list(cfg.get_value("plugin", "data", []))
	info.data_below = _list(cfg.get_value("plugin", "data_below", []))
	var over: Variant = cfg.get_value("plugin", "takes_over", {})
	info.takes_over = over if over is Dictionary else {}
	if cfg.has_section("options"):
		for key in cfg.get_section_keys("options"):
			var spec: Variant = cfg.get_value("options", key)
			var why := info.add_option(key, spec if spec is Dictionary else {})
			if why != "":
				push_warning("Plugin %s: option %s in %s %s; left out." % [info.id, key, cfg_path, why])
	var api: Variant = cfg.get_value("plugin", "api", 0)
	if api is String and (api as String).strip_edges().is_valid_int():
		api = (api as String).strip_edges().to_int()
	info.api = int(api) if api is int or api is float else 0
	if info.api < PluginHost.API_OLDEST or info.api > PluginHost.API_VERSION:
		info.problem = "made for plugin API %d, the game has %d" % [info.api, PluginHost.API_VERSION]
	elif info.entry.is_empty() or info.entry.get_extension() != "gd":
		info.problem = "no entry script (.gd) in plugin.cfg"
	else:
		var missing := Array(info.requires).filter(func(f: String) -> bool: return not PluginHost.FEATURES.has(f))
		if not missing.is_empty():
			info.problem = "needs %s, which the game does not have" % ", ".join(PackedStringArray(missing))
	for layer in info.layers:
		if not layer in PluginHost.LAYERS:
			push_warning("Plugin %s: unknown layer \"%s\" in %s." % [info.id, layer, cfg_path])
	info.manifest_options = info.options.duplicate(true)
	return info


## Its plugin.cfg read again (switching it on: PluginHost.switch): the manifest's fields and problem
## as read now (another API version, a feature the game lacks); an id that changed is a problem
## (until the next start). Only while it is not loaded.
func refresh() -> void:
	if plugin != null or id.is_empty():
		return
	var again := PluginInfo.read(dir.path_join("plugin.cfg"), source, is_default)
	if again.id != id:
		problem = "its id changed to %s (restart the game)" % again.id if again.problem.is_empty() else again.problem
		return
	for field in ["name", "version", "api", "entry", "layers", "depends", "after", "before", "requires", "description", "default_on", "data", "data_below", "takes_over", "options", "manifest_options", "problem"]:
		set(field, again.get(field))


## What a launch gave it, gone once it is switched off (PluginHost.switch): why it failed or was
## skipped, its sim_reason, its pieces, the options its code declared.
func reset_runtime() -> void:
	failed = ""
	skipped = ""
	sim_reason = ""
	has_pieces = false
	options = manifest_options.duplicate(true)


## A broken entry for `from` (an archive) that is never loaded: `why` its problem.
static func broken(from: String, why: String) -> PluginInfo:
	var info := PluginInfo.new()
	info.source = from
	info.name = from.get_file()
	info.problem = why
	return info


## Option `key` declared with `spec` (type, label, default ...; see the header), normalised; returns
## why it cannot be ("" when added). A key declared again is replaced.
func add_option(key: String, spec: Dictionary) -> String:
	if key.strip_edges().is_empty():
		return "has no key"
	var type := str(spec.get("type", ""))
	var out := {"key": key, "type": type, "label": str(spec.get("label", key))}
	match type:
		"bool":
			var d: Variant = spec.get("default", false)
			if not (d is bool or d is int):
				return "default must be true or false"
			out["default"] = bool(d)
		"choice":
			var choices := _list(spec.get("choices", []))
			if choices.is_empty():
				return "has no choices"
			out["choices"] = choices
			var d := str(spec.get("default", choices[0]))
			out["default"] = d if d in choices else choices[0]
		"int":
			var lo: Variant = spec.get("min")
			var hi: Variant = spec.get("max")
			if not (lo is int or lo is float) or not (hi is int or hi is float) or int(hi) < int(lo):
				return "needs a min and a max (min <= max)"
			out["min"] = int(lo)
			out["max"] = int(hi)
			out["step"] = maxi(1, int(spec.get("step", 1)))
			var d: Variant = spec.get("default", lo)
			out["default"] = clampi(int(d) if d is int or d is float else int(lo), int(lo), int(hi))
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


## Option `key`'s declaration, {} when it has none.
func option_spec(key: String) -> Dictionary:
	for spec in options:
		if spec["key"] == key:
			return spec
	return {}


## Option `spec` changes the race (its "race", else any of a plugin with the sim or track layer, a
## sim_reason or track pieces).
func affects_race(spec: Dictionary) -> bool:
	if spec.has("race"):
		return bool(spec["race"])
	return ("sim" in layers or "track" in layers or not sim_reason.is_empty() or has_pieces)


## The options that change the race (affects_race), in order.
func race_options() -> Array[Dictionary]:
	var out: Array[Dictionary] = []
	for spec in options:
		if affects_race(spec):
			out.append(spec)
	return out


## `v` is a value option `spec` takes (the right type, one of its choices, in its range).
static func takes_value(spec: Dictionary, v: Variant) -> bool:
	match str(spec.get("type", "")):
		"bool":
			return v is bool
		"choice":
			return v is String and v in spec["choices"]
		"int":
			return v is int and int(v) >= int(spec["min"]) and int(v) <= int(spec["max"])
	return false


## `v` as option `spec` keeps it: the value when it takes it, an int's clamped, else the default.
static func fit_value(spec: Dictionary, v: Variant) -> Variant:
	if str(spec.get("type", "")) == "int" and (v is int or v is float):
		return clampi(int(v), int(spec["min"]), int(spec["max"]))
	return v if takes_value(spec, v) else spec.get("default")


## The entry script's path.
func entry_path() -> String:
	return dir.path_join(entry)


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


## Letters, digits, "_", "-" and ".", starting with a letter or digit (so never "." or "..",
## which would put data_dir outside plugin_data/).
static func _valid_id(s: String) -> bool:
	if s.is_empty() or not (s[0] >= "a" and s[0] <= "z" or s[0] >= "A" and s[0] <= "Z" or s[0] >= "0" and s[0] <= "9"):
		return false
	for c in s:
		if not (c == "_" or c == "-" or c == "." or (c >= "a" and c <= "z") or (c >= "A" and c <= "Z") or (c >= "0" and c <= "9")):
			return false
	return true
