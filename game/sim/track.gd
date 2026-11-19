class_name Track
extends RefCounted
## Parsed Stunts .TRK file: 30x30 grid of items and terrain, plus skybox.
## Both grids are stored in file order; index with row * SIZE + col.
## Plugin pieces (not in the original; TrackRegistry): a .TRX sidecar beside the .TRK (TRX beside TRK,
## trx beside trk), a ConfigFile (docs/formats.md) naming the plugins and their versions and each piece
## placed (plugin, piece, col, row: its anchor tile in file order), and those plugins' race options'
## values (TrackRegistry; [options.<id>] as a replay's .RPX has them). The .TRK holds each piece's
## stand-in original piece, so it opens in DOS Stunts; with no sidecar the track is exactly the .TRK.

const SIZE := 30
const FILE_SIZE := 1802

var items := PackedByteArray()
var terrain := PackedByteArray()
var skybox := 0
## The file's last byte (td15_terr_map_main's 901st), kept for a replay file.
var tail := 0
## The sidecar's plugin pieces: {plugin, piece, col, row} (empty: a vanilla track), and its plugins:
## id -> version. sidecar_problem: why a sidecar could not be read ("" none or read).
var pieces: Array[Dictionary] = []
var plugins := {}
var sidecar_problem := ""
## The race option values of those plugins: id -> {key: value} (PluginHost.option_values_of).
var options := {}
## Format 2 has [options.<id>] sections; a sidecar without them is written as format 1.
const SIDECAR_FORMAT := 2


static func load_file(path: String) -> Track:
	var bytes := FileAccess.get_file_as_bytes(path)
	if bytes.size() != FILE_SIZE:
		push_error("%s: expected %d bytes, got %d" % [path, FILE_SIZE, bytes.size()])
		return null
	var track := from_bytes(bytes)
	track.read_sidecar(path)
	return track


## A track from its file's 1802 bytes (a .TRK, or td14 and td15 in a replay file).
static func from_bytes(bytes: PackedByteArray) -> Track:
	var track := Track.new()
	track.items = bytes.slice(0, SIZE * SIZE)
	track.skybox = bytes[SIZE * SIZE]
	track.terrain = bytes.slice(SIZE * SIZE + 1, SIZE * SIZE + 1 + SIZE * SIZE)
	track.tail = bytes[FILE_SIZE - 1]
	return track


## The file's 1802 bytes.
func to_bytes() -> PackedByteArray:
	var bytes := items.duplicate()
	bytes.append(skybox)
	bytes.append_array(terrain)
	bytes.append(tail)
	return bytes


## The sidecar's path for the track at `path`: TRX beside a TRK (trx beside trk), else ".trx" added.
static func sidecar_path(path: String) -> String:
	var ext := path.get_extension()
	if ext.to_lower() != "trk":
		return path + ".trx"
	return path.get_basename() + "." + ("TRX" if ext == ext.to_upper() else "trx")


## The sidecar beside `path`, found in either case (a DOS name), "" when there is none.
static func find_sidecar(path: String) -> String:
	var own := sidecar_path(path)
	if FileAccess.file_exists(own):
		return own
	var dir := path.get_base_dir()
	var want := own.get_file().to_lower()
	if DirAccess.dir_exists_absolute(dir):
		for f in DirAccess.get_files_at(dir):
			if f.to_lower() == want:
				return dir.path_join(f)
	return ""


## A downloaded sidecar (.TRX, or a replay's .RPX) as a ConfigFile, or null when it cannot be read
## or holds anything but plain data: its text is refused before parsing when it names an Object or a
## Resource (ConfigFile's parser would build or load them), and after when a value is not plain.
static func load_sidecar_config(file: String) -> ConfigFile:
	var text := FileAccess.get_file_as_string(file)
	if FileAccess.get_open_error() != OK:
		return null
	var re := RegEx.create_from_string("\\b(Object|Resource|ExtResource|SubResource)\\s*\\(")
	if re.search(text) != null:
		return null
	var cfg := ConfigFile.new()
	if cfg.parse(text) != OK:
		return null
	for section in cfg.get_sections():
		for key in cfg.get_section_keys(section):
			if not _plain(cfg.get_value(section, key)):
				return null
	return cfg


## No objects, callables or signals, at any depth.
static func _plain(v: Variant) -> bool:
	match typeof(v):
		TYPE_OBJECT, TYPE_CALLABLE, TYPE_SIGNAL, TYPE_RID:
			return false
		TYPE_ARRAY:
			for e: Variant in v:
				if not _plain(e):
					return false
		TYPE_DICTIONARY:
			for k: Variant in v:
				if not _plain(k) or not _plain(v[k]):
					return false
	return true


## The sidecar beside `path` into pieces, plugins and options (none: all empty).
func read_sidecar(path: String) -> void:
	pieces = []
	plugins = {}
	options = {}
	sidecar_problem = ""
	var file := find_sidecar(path)
	if file.is_empty():
		return
	var cfg := load_sidecar_config(file)
	var loaded := cfg != null
	var format := int(cfg.get_value("trx", "format", 0)) if loaded else 0
	if not loaded:
		sidecar_problem = "%s cannot be read" % file.get_file()
	elif format < 1 or format > SIDECAR_FORMAT:
		sidecar_problem = "%s is of format %d" % [file.get_file(), format]
	else:
		take_pieces(cfg.get_value("plugins", "versions", {}), cfg.get_value("pieces", "tiles", []))
		for section in cfg.get_sections():
			if section.begins_with("options.") and section.length() > 8:
				var values := {}
				for key in cfg.get_section_keys(section):
					values[key] = cfg.get_value(section, key)
				options[section.substr(8)] = values
	if not sidecar_problem.is_empty():
		push_warning("%s: %s; the track is refused." % [path, sidecar_problem])


## pieces and plugins from a sidecar's values (a .TRX's or a replay's .RPX); a malformed one sets
## sidecar_problem.
func take_pieces(versions: Variant, tiles: Variant) -> void:
	pieces = []
	plugins = {}
	if not (versions is Dictionary) or not (tiles is Array):
		sidecar_problem = "a malformed sidecar"
		return
	for id: Variant in versions:
		plugins[str(id)] = str(versions[id])
	for t: Variant in tiles:
		if not (t is Dictionary) or not plugins.has(str(t.get("plugin", ""))) or not _on_map(t.get("col", -1)) or not _on_map(t.get("row", -1)):
			sidecar_problem = "a malformed sidecar"
			pieces = []
			return
		pieces.append({"plugin": str(t["plugin"]), "piece": str(t.get("piece", "")), "col": int(t["col"]), "row": int(t["row"])})


static func _on_map(v: Variant) -> bool:
	return (v is int or v is float) and int(v) >= 0 and int(v) < SIZE


## The sidecar's values: [versions, tiles] (take_pieces').
func pieces_value() -> Array:
	var tiles := []
	for p in pieces:
		tiles.append({"plugin": p["plugin"], "piece": p["piece"], "col": p["col"], "row": p["row"]})
	return [plugins.duplicate(), tiles]


## Writes (or, with no pieces, removes) the sidecar of the track written at `path`. Returns 0, or
## the error of the write or removal.
func write_sidecar(path: String) -> int:
	var old := find_sidecar(path)
	if pieces.is_empty():
		return DirAccess.remove_absolute(old) if not old.is_empty() else 0
	var cfg := ConfigFile.new()
	var value := pieces_value()
	cfg.set_value("trx", "format", SIDECAR_FORMAT if not options.is_empty() else 1)
	cfg.set_value("plugins", "versions", value[0])
	cfg.set_value("pieces", "tiles", value[1])
	for id: String in options:
		for key: String in options[id]:
			cfg.set_value("options." + id, key, options[id][key])
	return cfg.save(old if not old.is_empty() else sidecar_path(path))
