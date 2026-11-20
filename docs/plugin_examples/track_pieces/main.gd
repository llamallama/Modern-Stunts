extends StuntsPlugin
## Example track pieces, each on an original stand-in the .TRK holds; the
## opponent follows the stand-ins' route. Surface (Ice/Dirt) is a race option.


func _plugin_loaded() -> void:
	var icon := _icon()
	add_piece("ice_road", {"stand_in": 0x04, "label": "Ice Road", "icon": icon, "model": _model, "point": _icy})
	add_piece("ice_road_ew", {"stand_in": 0x05, "label": "Ice Road", "icon": _turned(icon), "model": _model, "point": _icy})
	add_piece("icy_turn", {"stand_in": 0x0A, "label": "Icy Large Turn", "point": _icy, "path": _forgiving})


## Runs in the fixed tick (integers only): the road alone as ice or dirt.
func _icy(hit: TrackMap.Hit, _pos: Vector3i, _prev: Vector3i, _tile: Dictionary) -> void:
	if hit.surface == TrackMap.ROAD:
		hit.surface = TrackMap.DIRT if str(get_option("surface")) == "Dirt" else TrackMap.ICE


## detect_penalty on the turn: a shortcut across it costs nothing.
func _forgiving(found: Dictionary, _tile: Dictionary) -> void:
	if int(found["counter"]) > 3:
		found["counter"] = 0


## A pale blue slab the road's width along the tile, turned with the stand-in.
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


## The editor's icon: a pale stripe down the tile, the rest see-through.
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
