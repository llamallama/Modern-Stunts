class_name TrackRegistry
extends RefCounted
## Track pieces plugins add (feature "track_pieces"), each stored in the .TRK
## as an original stand-in piece; docs/plugins/track-pieces.md has the spec.

## The element ids a stand-in may be: an original piece, not a filler.
const STAND_IN_MAX := 0xE9

## pboxshape's stride: 6 x 6 cells a category, category 0 the terrain.
const PBOX_STRIDE := 0x24

## A piece spec's keys and their types (PluginHost.warn_spec warns otherwise).
const PIECE_KEYS := {"stand_in": [TYPE_INT, TYPE_FLOAT], "label": [TYPE_STRING, TYPE_STRING_NAME], "category": [TYPE_INT, TYPE_FLOAT],
	"icon": [TYPE_OBJECT], "model": [TYPE_CALLABLE], "point": [TYPE_CALLABLE], "path": [TYPE_CALLABLE], "solids": [TYPE_CALLABLE]}

var host: PluginHost
## The elements TEDIT.PRE's pbox offers (_placeable), with -1 once read.
var _pbox_ids := {}
## "plugin/name" -> spec plus plugin, name, span; in the order added.
var pieces := {}


func _init(plugin_host: PluginHost = null) -> void:
	host = plugin_host


static func key(plugin: String, piece_name: String) -> String:
	return plugin + "/" + piece_name


## False, with a warning, for a taken or empty name or a stand-in the original's
## editor does not place.
func add_piece(piece_name: String, spec: Dictionary, owner := "") -> bool:
	owner = PluginHost.owner_or(owner)
	var tag := "[%s] " % owner if owner != "" else ""
	var stand_in := int(spec.get("stand_in", 0))
	if piece_name.is_empty() or owner.is_empty() or pieces.has(key(owner, piece_name)):
		push_warning("%strack piece \"%s\" %s; not added." % [tag, piece_name, "is taken" if pieces.has(key(owner, piece_name)) else "needs a name and its plugin"])
		return false
	if stand_in < 1 or stand_in > STAND_IN_MAX or not _placeable(stand_in):
		push_warning("%strack piece %s: stand_in 0x%02X is not a piece the original's editor places; not added." % [tag, piece_name, stand_in])
		return false
	PluginHost.warn_spec(spec, PIECE_KEYS, "track piece %s" % piece_name, owner)
	var entry := spec.duplicate()
	entry["plugin"] = owner
	entry["name"] = piece_name
	entry["stand_in"] = stand_in
	entry["span"] = int(TrackObjects.TABLE[stand_in][4])
	entry["label"] = str(spec.get("label", piece_name))
	entry["category"] = int(spec.get("category", 0))
	pieces[key(owner, piece_name)] = entry
	var info := host.info_of(owner) if host != null else null
	if info != null:
		info.has_pieces = true  # its options then affect the race by default
	var model: Variant = spec.get("model")
	if model is Callable and host != null and host.game != null:
		host.game.views.set_piece_model(key(owner, piece_name), model, owner)
	return true


## Whether TEDIT.PRE's pbox (categories 1-10) offers `e`, as the original's
## editor places only those; any piece when TEDIT.PRE is missing.
func _placeable(e: int) -> bool:
	if _pbox_ids.is_empty():
		var dir := host.game.data_dir() if host != null and host.game != null else ""
		var path := dir.path_join("TEDIT.PRE") if dir != "" else ""
		var res := ResFile.load_file(path) if path != "" and FileAccess.file_exists(path) else null
		var pbox: PackedByteArray = res.chunks.get("pbox", PackedByteArray()) if res != null else PackedByteArray()
		_pbox_ids[-1] = true  # read once
		for i in range(PBOX_STRIDE, mini(pbox.size(), PBOX_STRIDE * 11)):
			if pbox[i] != 0 and pbox[i] < 0xFD:
				_pbox_ids[pbox[i]] = true
	return _pbox_ids.size() == 1 or _pbox_ids.has(e)


func piece(plugin: String, piece_name: String) -> Dictionary:
	return pieces.get(key(plugin, piece_name), {})


## The running plugins' pieces, in the order added (the editor's plugin pages).
func editor_pieces() -> Array[Dictionary]:
	var out: Array[Dictionary] = []
	for k: String in pieces:
		var p: Dictionary = pieces[k]
		if host == null or host.running(str(p["plugin"])):
			out.append(p)
	return out


## Why `track` cannot race with the plugins running, "" when it can; missing
## pieces and option values are checked only once every plugin is there.
static func problem(plugin_host: PluginHost, track: Track) -> String:
	if track == null:
		return ""
	if not track.sidecar_problem.is_empty():
		return track.sidecar_problem
	var lines := PackedStringArray()
	for id: String in track.plugins:
		var want := str(track.plugins[id])
		var info := plugin_host.info_of(id) if plugin_host != null else null
		if info == null or info.plugin == null or not info.failed.is_empty():
			lines.append("%s %s (not on)" % [id, want])
		elif info.version != want:
			lines.append("%s %s (on: %s)" % [id, want, info.version])
	if lines.is_empty():
		lines = missing_pieces(plugin_host, track)
		if plugin_host != null:
			lines.append_array(plugin_host.race_option_problem(track.options, track.plugins))
	return "\n".join(lines)


## The pieces `track` places that their plugins do not have, once each.
static func missing_pieces(plugin_host: PluginHost, track: Track) -> PackedStringArray:
	var lines := PackedStringArray()
	if plugin_host == null or track == null:
		return lines
	var seen := {}
	for p in track.pieces:
		var k := key(str(p["plugin"]), str(p["piece"]))
		if not seen.has(k) and plugin_host.track.piece(str(p["plugin"]), str(p["piece"])).is_empty():
			seen[k] = true
			lines.append("%s: no piece %s" % [p["plugin"], p["piece"]])
	return lines


## Their models go with ViewRegistry.remove_owner.
func remove_owner(owner: String) -> void:
	for k: String in pieces.keys():
		if pieces[k]["plugin"] == owner:
			pieces.erase(k)


func clear() -> void:
	pieces = {}
