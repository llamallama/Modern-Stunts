class_name Track
extends RefCounted
## A .TRK (30x30 items and terrain in file order, row * SIZE + col) and its .TRX
## sidecar of plugin pieces (docs/formats.md).

const SIZE := 30
const FILE_SIZE := 1802
## The item and terrain maps' length in bytes, with the file's last byte.
const MAP_BYTES := SIZE * SIZE + 1

var items := PackedByteArray()
var terrain := PackedByteArray()
var skybox := 0
## The file's last byte (td15_terr_map_main's 901st), kept for a replay file.
var tail := 0
## {plugin, piece, col, row} per piece and plugin id -> version;
## sidecar_problem says why a sidecar could not be read.
var pieces: Array[Dictionary] = []
var plugins := {}
var sidecar_problem := ""
## Those plugins' race option values: id -> {key: value}.
var options := {}
## Format 2 has [options.<id>] sections; a sidecar without them is written as 1.
const SIDECAR_FORMAT := 2


## td14 and td15 in the VM from two buffers of MAP_BYTES from the offsets.
static func load_maps(vm: BtoVm, items_in: PackedByteArray, items_at: int, terrain_in: PackedByteArray, terrain_at: int) -> void:
	for i in MAP_BYTES:
		vm.set_far_byte("td14_elem_map_main", i, items_in[items_at + i])
		vm.set_far_byte("td15_terr_map_main", i, terrain_in[terrain_at + i])


static func load_file(path: String) -> Track:
	var bytes := ResFile.read_capped(path, FILE_SIZE)
	if bytes.size() != FILE_SIZE:
		push_warning("%s: not a track (%d bytes needed)" % [path, FILE_SIZE])
		return null
	var track := from_bytes(bytes)
	track.read_sidecar(path)
	return track


## A track from 1802 bytes: a .TRK, or a replay file's td14 and td15.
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


## TRX beside a TRK (trx beside trk), else ".trx" appended.
static func sidecar_path(path: String) -> String:
	var ext := path.get_extension()
	if ext.to_lower() != "trk":
		return path + ".trx"
	return path.get_basename() + "." + ("TRX" if ext == ext.to_upper() else "trx")


## The sidecar beside `path` in either case (DOS names), "" when there is none.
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


## The sidecar beside `path` into pieces, plugins and options (none: all empty).
func read_sidecar(path: String) -> void:
	pieces = []
	plugins = {}
	options = {}
	sidecar_problem = ""
	var file := find_sidecar(path)
	if file.is_empty():
		return
	var cfg: Variant = SidecarText.load_file(file)  # not ConfigFile: untrusted file
	var loaded := cfg is Dictionary
	var format := SidecarText.number(SidecarText.value(cfg, "trx", "format", 0)) if loaded else 0
	if not loaded:
		sidecar_problem = "%s cannot be read" % file.get_file()
	elif format < 1 or format > SIDECAR_FORMAT:
		sidecar_problem = "%s is of format %d" % [file.get_file(), format]
	else:
		take_pieces(SidecarText.value(cfg, "plugins", "versions", {}), SidecarText.value(cfg, "pieces", "tiles", []))
		for section: String in cfg:
			if section.begins_with("options.") and section.length() > 8:
				options[section.substr(8)] = (cfg[section] as Dictionary).duplicate()
	if not sidecar_problem.is_empty():
		push_warning("%s: %s; the track is refused." % [path, sidecar_problem])


## pieces and plugins from a .TRX's or .RPX's values; malformed ones set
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


## Writes, or with no pieces removes, the sidecar of the track at `path`;
## returns the error, 0 for none.
func write_sidecar(path: String) -> int:
	var old := find_sidecar(path)
	if pieces.is_empty():
		return DirAccess.remove_absolute(old) if not old.is_empty() else 0
	if SafeWrite.any_link([old, sidecar_path(path)]):
		return ERR_FILE_NO_PERMISSION
	var cfg := ConfigFile.new()
	var value := pieces_value()
	cfg.set_value("trx", "format", SIDECAR_FORMAT if not options.is_empty() else 1)
	cfg.set_value("plugins", "versions", value[0])
	cfg.set_value("pieces", "tiles", value[1])
	for id: String in options:
		for key: String in options[id]:
			cfg.set_value("options." + id, key, options[id][key])
	return cfg.save(old if not old.is_empty() else sidecar_path(path))
