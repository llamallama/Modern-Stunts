class_name TrackRegistry
extends RefCounted
## Track pieces plugins add (not in the original; PluginHost.track, feature "track_pieces"). No flags
## or env vars.
##
## The element byte has no room for them (TrackObjects.TABLE fills 0x00-0xE9, 0xFD-0xFF are the
## fillers), so a plugin piece is never stored by id: each names a stand-in, an original piece of the
## same footprint (1x1 or 2x2 by its span), and the .TRK holds that stand-in while a .TRX sidecar
## beside it (Track) names the plugin, its version, the piece and its anchor tile. DOS Stunts opens
## such a track with the stand-ins; a .TRK without a .TRX is exactly the original's.
##
## add_piece(name, spec, owner): spec
##   stand_in: int (required) the original element the .TRK holds, one of the pieces the original's
##             editor offers (TEDIT.PRE's pbox; not 0x02, 0x03 or the signs and fences); its footprint, its
##             terrain rules in the editor (sub_2C81C), its path (track_setup: the track check, the
##             penalty pieces, the start; the road's exits are the stand-in's, so a piece picks the
##             stand-in whose exits its road has) and the computer opponent's route (the stand-in's)
##   label:    String, the editor's name of the piece (default the name)
##   category: int 1-10, the TEDIT category whose plugin page lists it (default the stand-in's, else 1)
##   icon:     StuntsSprite (StuntsPlugin.load_sprite) or Image: the editor's picture over the tile's
##             terrain, 16 pixels a tile, transparent pixels showing the terrain (default the stand-in's)
##   model:    Callable(info: Dictionary) -> Node3D: the race's drawing in place of the stand-in's,
##             placed and turned as the stand-in's shape (info as ViewRegistry's element models', with
##             plugin, piece and stand_in), kept as ViewRegistry.set_piece_model's (a renderer may
##             replace or wrap it); default the stand-in drawn (ViewRegistry's element model for it,
##             else the original's)
##   point:    Callable(hit: TrackMap.Hit, pos: Vector3i, prev: Vector3i, tile: Dictionary): each
##             build_track_object result (the stand-in's, run in BtoVm) for a point on its tiles,
##             changed in place (surface, plane: any of GAME.PRE's, terrain_height, walls); default
##             the stand-in's as they are
##   path:     Callable(found: Dictionary, tile: Dictionary): detect_penalty's result for the player on
##             its tiles ({found, piece, counter}: counter > 3 a penalty of counter * 3 s), changed in
##             place; default the stand-in's
##   solids:   Callable(objects: Array[Vector3i], at: Vector2i, tile: Dictionary): bto_auxiliary1's
##             solid objects (the stand-in's, world positions in TrackMap.OBJECT_BOX's reach) for the
##             car on tile `at` (col, row: file order) of the piece, changed in place (added, moved,
##             taken out); default the stand-in's
## `tile` is a read-only Dictionary: plugin, piece, stand_in, col, row (the anchor, file order: row 0
## the southmost), span, center (Vector2i: the element centre build_track_object's plane origins are
## relative to). point, path and solids run in the race's fixed tick: deterministic, integers, no clock.
## A race on a track with plugin pieces (PieceMap) records their plugins in a replay's sidecar and
## never enters a .HIG table. Their plugins' options that change the race (PluginInfo.affects_race;
## by default all but key bindings) are recorded in the .TRX (Track.options: the settings' values when
## the editor leaves or saves the track) and stand in for the settings in a race on it, as a replay's
## do (TrackView; a replay's own values first). A track whose sidecar names a plugin not running at
## its version, a piece it does not have, or a recorded option value that cannot be applied
## (PluginHost.race_option_problem, the replay sidecar's rules) is refused (problem; the menus say why). A failed plugin's pieces stay
## registered but its tracks are refused and its pieces leave the editor.

## The element ids a stand-in may be: an original piece, not a filler.
const STAND_IN_MAX := 0xE9

## pboxshape's stride (TrackEditor.BOX_STRIDE): 6 x 6 cells a category, category 0 the terrain.
const PBOX_STRIDE := 0x24

## The keys a piece's spec may have, and their types (warned otherwise, PluginHost.warn_spec).
const PIECE_KEYS := {"stand_in": [TYPE_INT, TYPE_FLOAT], "label": [TYPE_STRING, TYPE_STRING_NAME], "category": [TYPE_INT, TYPE_FLOAT],
	"icon": [TYPE_OBJECT], "model": [TYPE_CALLABLE], "point": [TYPE_CALLABLE], "path": [TYPE_CALLABLE], "solids": [TYPE_CALLABLE]}

var host: PluginHost
## The elements TEDIT.PRE's pbox offers (_placeable), with -1 once read.
var _pbox_ids := {}
## "plugin/name" -> spec (with plugin, name, stand_in, span, label, category), in the order added.
var pieces := {}


func _init(plugin_host: PluginHost = null) -> void:
	host = plugin_host


static func key(plugin: String, piece_name: String) -> String:
	return plugin + "/" + piece_name


## Piece `piece_name` of plugin `owner` (see the header); false, with a warning, for a taken or empty
## name or a stand-in that is not an original piece.
func add_piece(piece_name: String, spec: Dictionary, owner := "") -> bool:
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
		info.has_pieces = true  # its options change the race by default (PluginInfo.affects_race)
	var model: Variant = spec.get("model")
	if model is Callable and host != null and host.game != null:
		host.game.views.set_piece_model(key(owner, piece_name), model, owner)  # ViewRegistry's, which renderers see
	return true


## Whether element `e` is one of the pieces TEDIT.PRE's pbox (categories 1-10) offers, as the
## original's editor places only those; any original piece when the game folder's TEDIT.PRE is not
## there to say.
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


## Plugin `plugin`'s piece `piece_name`, {} when there is none.
func piece(plugin: String, piece_name: String) -> Dictionary:
	return pieces.get(key(plugin, piece_name), {})


## The pieces of the plugins running, in the order added (the editor's plugin pages).
func editor_pieces() -> Array[Dictionary]:
	var out: Array[Dictionary] = []
	for k: String in pieces:
		var p: Dictionary = pieces[k]
		if host == null or host.running(str(p["plugin"])):
			out.append(p)
	return out


## Why `track` cannot be used with the plugins running ("" it can): its sidecar unreadable, each plugin
## it names that is not running at its version; with none, each piece its plugin does not have and
## each recorded race option value that cannot be applied (PluginHost.race_option_problem).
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


## The pieces `track` places that their plugins do not have, once each ("plugin: no piece name").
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


## Plugin `owner`'s pieces gone (switched off; their models go with ViewRegistry.remove_owner).
func remove_owner(owner: String) -> void:
	for k: String in pieces.keys():
		if pieces[k]["plugin"] == owner:
			pieces.erase(k)


## Everything let go (PluginHost.shutdown).
func clear() -> void:
	pieces = {}
