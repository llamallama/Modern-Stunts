class_name PluginInfo
extends RefCounted
## One plugin found by PluginHost: its manifest, plugin.cfg (a ConfigFile, section [plugin]), and
## what became of it this launch.
##   id       required: letters, digits, "_", "-" and "."; unique among the plugins found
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
## On in the settings when the game started.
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
	info.layers = _list(cfg.get_value("plugin", "layers", []))
	info.depends = _list(cfg.get_value("plugin", "depends", []))
	info.after = _list(cfg.get_value("plugin", "after", []))
	info.before = _list(cfg.get_value("plugin", "before", []))
	info.requires = _list(cfg.get_value("plugin", "requires", []))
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
	return info


## A broken entry for `from` (an archive) that is never loaded: `why` its problem.
static func broken(from: String, why: String) -> PluginInfo:
	var info := PluginInfo.new()
	info.source = from
	info.name = from.get_file()
	info.problem = why
	return info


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


static func _valid_id(s: String) -> bool:
	for c in s:
		if not (c == "_" or c == "-" or c == "." or (c >= "a" and c <= "z") or (c >= "A" and c <= "Z") or (c >= "0" and c <= "9")):
			return false
	return true
