extends StuntsPlugin
## An example track piece plugin: three pieces of TrackRegistry, each on an original stand-in of its
## footprint, which the .TRK holds (the .TRX beside it names these). No flags or env vars.
##   ice_road     stand-in 0x04 (straight road, north-south): ice on its road, a pale blue model in
##                place of the road, an icon of its own
##   ice_road_ew  stand-in 0x05 (east-west): the same turned
##   icy_turn     stand-in 0x0A (a large turn, 2 x 2): ice on its road, the turn's own drawing and
##                icon, and no penalty while on it (its path callable)
## The opponent follows the stand-ins' route (the original's, from track_setup). point and path run in
## the race's fixed tick: integers only, no clock. The Surface option (Ice or Dirt) is a race option:
## a track's .TRX records the value it was saved with and get_option gives that one in its races (a
## replay's own while one plays).


func _plugin_loaded() -> void:
	var icon := _icon()
	add_piece("ice_road", {"stand_in": 0x04, "label": "Ice Road", "icon": icon, "model": _model, "point": _icy})
	add_piece("ice_road_ew", {"stand_in": 0x05, "label": "Ice Road", "icon": _turned(icon), "model": _model, "point": _icy})
	add_piece("icy_turn", {"stand_in": 0x0A, "label": "Icy Large Turn", "point": _icy, "path": _forgiving})


## build_track_object's result on the piece's tiles: its road (and only the road) as ice (or dirt).
func _icy(hit: TrackMap.Hit, _pos: Vector3i, _prev: Vector3i, _tile: Dictionary) -> void:
	if hit.surface == TrackMap.ROAD:
		hit.surface = TrackMap.DIRT if str(get_option("surface")) == "Dirt" else TrackMap.ICE


## detect_penalty on the turn: a shortcut across it costs nothing.
func _forgiving(found: Dictionary, _tile: Dictionary) -> void:
	if int(found["counter"]) > 3:
		found["counter"] = 0


## A flat pale blue slab the road's width along the tile, turned with the stand-in (info.rotation).
func _model(_info: Dictionary) -> Node3D:
	var mesh := BoxMesh.new()
	mesh.size = Vector3(3.2, 0.04, 10.24)  # ShapeMesh.SCALE: 0.01 per original unit
	var material := StandardMaterial3D.new()
	material.albedo_color = Color(0.75, 0.9, 1.0)
	mesh.material = material
	var node := MeshInstance3D.new()
	node.mesh = mesh
	node.position.y = 0.02
	var root := Node3D.new()
	root.add_child(node)
	return root


## The editor's icon: a pale stripe down the tile, the rest transparent (the terrain shows).
static func _icon() -> Image:
	var img := Image.create(16, 16, false, Image.FORMAT_RGBA8)
	img.fill(Color(0, 0, 0, 0))
	for y in 16:
		for x in range(5, 11):
			img.set_pixel(x, y, Color(0.75, 0.9, 1.0) if x != 5 and x != 10 else Color(0.3, 0.3, 0.3))
	return img


static func _turned(img: Image) -> Image:
	var out := img.duplicate() as Image
	out.rotate_90(CLOCKWISE)
	return out
