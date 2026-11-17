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
##   stand_in: int (required) the original element (1 to 0xE9) the .TRK holds; its footprint, its
##             terrain rules in the editor (sub_2C81C), its path (track_setup: the track check, the
##             penalty pieces, the start), its solid objects and the computer opponent's route (the
##             opponent follows the stand-in's route; a piece cannot give it another)
##   label:    String, the editor's name of the piece (default the name)
##   category: int 1-10, the TEDIT category whose plugin page lists it (default the stand-in's, else 1)
##   icon:     StuntsSprite (StuntsPlugin.load_sprite) or Image: the editor's picture over the tile's
##             terrain, 16 pixels a tile, transparent pixels showing the terrain (default the stand-in's)
##   model:    Callable(info: Dictionary) -> Node3D: the race's drawing in place of the stand-in's,
##             placed and turned as the stand-in's shape (info as ViewRegistry's element models', with
##             plugin, piece and stand_in); default the stand-in drawn
##   point:    Callable(hit: TrackMap.Hit, pos: Vector3i, prev: Vector3i, tile: Dictionary): each
##             build_track_object result (the stand-in's, run in BtoVm) for a point on its tiles,
##             changed in place (surface, plane: any of GAME.PRE's, terrain_height, walls); default
##             the stand-in's as they are
##   path:     Callable(found: Dictionary, tile: Dictionary): detect_penalty's result for the player on
##             its tiles ({found, piece, counter}: counter > 3 a penalty of counter * 3 s), changed in
##             place; default the stand-in's
## `tile` is a read-only Dictionary: plugin, piece, stand_in, col, row (the anchor, file order: row 0
## the southmost), span, center (Vector2i: the element centre build_track_object's plane origins are
## relative to). point and path run in the race's fixed tick: deterministic, integers, no clock.
## A race on a track with plugin pieces (PieceMap) records their plugins in a replay's sidecar and
## never enters a .HIG table. A track whose sidecar names a plugin not running at its version, or a
## piece it does not have, is refused (problem; the menus say why). A failed plugin's pieces stay
## registered but its tracks are refused and its pieces leave the editor.

## The element ids a stand-in may be: an original piece, not a filler.
const STAND_IN_MAX := 0xE9

var host: PluginHost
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
	if stand_in < 1 or stand_in > STAND_IN_MAX:
		push_warning("%strack piece %s: stand_in %d is not an original piece (1 to %d); not added." % [tag, piece_name, stand_in, STAND_IN_MAX])
		return false
	var entry := spec.duplicate()
	entry["plugin"] = owner
	entry["name"] = piece_name
	entry["stand_in"] = stand_in
	entry["span"] = int(TrackObjects.TABLE[stand_in][4])
	entry["label"] = str(spec.get("label", piece_name))
	entry["category"] = int(spec.get("category", 0))
	pieces[key(owner, piece_name)] = entry
	return true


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
## it names that is not running at its version, each piece its plugin does not have.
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
	if lines.is_empty() and plugin_host != null:
		var seen := {}
		for p in track.pieces:
			var k := key(str(p["plugin"]), str(p["piece"]))
			if not seen.has(k) and plugin_host.track.piece(str(p["plugin"]), str(p["piece"])).is_empty():
				seen[k] = true
				lines.append("%s: no piece %s" % [p["plugin"], p["piece"]])
	return "\n".join(lines)


## Everything let go (PluginHost.shutdown).
func clear() -> void:
	pieces = {}
