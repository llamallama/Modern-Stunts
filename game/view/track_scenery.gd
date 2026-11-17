class_name TrackScenery
extends RefCounted
## The track's shapes in the scene: terrain, border fences, elements with their overlays and hill
## bases, warning signs; the animated paints and which shape lines show from the camera.
## Tiles are addressed by column (east) and row (north), both from 0. The item grid is stored with
## row 0 first, the terrain grid with row 29 first.

const TILE := 10.24
## Height of elevated terrain (terrain byte 6), in original units.
const HILL_HEIGHT := 450.0
## Item bytes 0xFD-0xFF only reserve the tiles of a multi-tile element.
const FILLER_MIN := 0xFD
## byte_3C0C6: the paint of animated elements for each game frame (mod 16).
const ANIMATED_PAINT := [0, 0, 0, 0, 1, 1, 1, 1, 2, 2, 2, 2, 3, 3, 3, 3]

var track: Track
var _parent: Node3D
var _meshes: TrackMesh
var _sign_nodes: Array[MeshInstance3D] = []
## Elements with paint -1 (windmill, highway entrance lights, Joe's neon): their `placed` entries.
var _animated: Array[Dictionary] = []
var _shown_paint := 0
## Placed shapes: {node, name, rotation, unk, groups: [[line mask, node]], sector: the view sector its
## polygons were last given, -1 near, -2 none yet}.
var placed: Array[Dictionary] = []
## Set by TrackView: the plugins' track models (ViewRegistry.model), null or empty for none; and the
## nodes they made (not in `placed`: no view sectors, no animated paint).
var models: ViewRegistry
var plugin_models: Array[Node3D] = []
## Set by TrackView: the track's plugin pieces (PieceMap), null for none; a piece's model is drawn in
## place of its stand-in (and its overlay), the stand-in when it has none.
var pieces: PieceMap


## The shapes are added to `parent`.
func _init(parent: Node3D) -> void:
	_parent = parent


func setup(track_data: Track, meshes: TrackMesh) -> void:
	track = track_data
	_meshes = meshes


## Terrain, then the border fences, then the elements.
func build() -> void:
	_build_terrain()
	_build_fences()
	_build_items()


func terrain_at(col: int, row: int) -> int:
	return track.terrain[(Track.SIZE - 1 - row) * Track.SIZE + col]


func item_at(col: int, row: int) -> int:
	return track.items[row * Track.SIZE + col]


func _build_terrain() -> void:
	for row in Track.SIZE:
		for col in Track.SIZE:
			var t := terrain_at(col, row)
			if t == 0 or t >= TrackObjects.TERRAIN.size():
				continue
			# Elements sit on elevated land and slopes, and bring their own base.
			if item_at(col, row) != 0 and (t == 6 or (t >= 7 and t <= 10)):
				continue
			var entry: Array = TrackObjects.TERRAIN[t]
			if _plugin_model(true, t, t, t, col, row, entry[1], HILL_HEIGHT if t == 6 else 0.0, 0):
				continue
			place(entry[0], 0, entry[1], col + 0.5, row + 0.5, HILL_HEIGHT if t == 6 else 0.0)


## Border fences, seg003.asm (frame drawing, "Draw the fence"; the C port has the
## east 29 / south 29 corner wrong). At the highest detail level (detail_level 0)
## every tile on the map edge gets a shape: di picks fence_TrkObjCodes[di] (even
## = element 214 fenc, odd = 215 cfen, the corner) and word_3C0D6[di] (0, 0, 256,
## 256, 512, 512, 768, 768) as rotation, both at ground height.
const FENCE_ROTATION := [0, 0, 256, 256, 512, 512, 768, 768]


func _build_fences() -> void:
	var last := Track.SIZE - 1
	for row in Track.SIZE:
		for col in Track.SIZE:
			# the original's tile_south counts from the north edge (trackcenterpos[i] = (29 - i) * 1024 + 512), our row from the south
			var south := last - row
			var di := -1
			if col == 0:
				di = 7 if south == 0 else (5 if south == last else 6)
			elif col == last:
				di = 1 if south == 0 else (3 if south == last else 2)
			elif south == 0:
				di = 0
			elif south == last:
				di = 4
			if di < 0:
				continue
			var entry: Array = TrackObjects.TABLE[214] if di % 2 == 0 else TrackObjects.TERRAIN[0]
			place(entry[0], 0, FENCE_ROTATION[di], col + 0.5, row + 0.5, 0.0)


## update_frame (seg003.asm, loc_1A774): an element on a slope (terrain 7-10) is drawn as what
## subst_hillroad_track (run in BtoVm) makes of it, e.g. a road as its hill road or a ramp as the
## slope's ramp, and the tile's terrain is not drawn (_build_terrain leaves it out).
func _build_items() -> void:
	var vm := BtoVm.new()
	for row in Track.SIZE:
		for col in Track.SIZE:
			var id := item_at(col, row)
			if id == 0:
				continue
			var terrain := terrain_at(col, row)
			if terrain >= 7 and terrain <= 10:
				id = vm.substitute_hill_road(terrain, id) & 0xFF
			if id >= FILLER_MIN or id >= TrackObjects.TABLE.size():
				continue
			var obj: Array = TrackObjects.TABLE[id]
			var height := HILL_HEIGHT if terrain == 6 else 0.0
			if terrain == 6:
				_build_hill_base(obj[4], col, row)
			if pieces != null and _piece_model(id, terrain, col, row, obj[1], height, obj[4]):
				continue  # a plugin piece's model in place of its stand-in and overlay
			if _plugin_model(false, id, item_at(col, row), terrain, col, row, obj[1], height, obj[4]):
				continue  # the element and its overlay are the plugin's
			_add_object(obj, col, row, height)
			var overlay: int = obj[2]
			if overlay != 0:
				# the overlay (a road under the finish line or a span, a slope under a span)
				# must sit at the same height as its neighbours or seams show at tile joins
				_add_object(_overlay_object(overlay), col, row, height)


## A plugin's model for element or terrain `id` (ViewRegistry.model) put where the original's shape
## would be (a multi-tile element on its tiles' shared corner); false when it has none.
func _plugin_model(terrain: bool, id: int, track_id: int, terrain_id: int, col: int, row: int, rotation: int, height: float, span: int) -> bool:
	if models == null or not models.has_models():
		return false
	var x := col + 0.5 + (0.5 if span & 2 else 0.0)
	var z := row + 0.5 - (0.5 if span & 1 else 0.0)
	var pos := Vector3(x * TILE, height * ShapeMesh.SCALE, -z * TILE)
	var node := models.model(terrain, id, {"id": id, "track_id": track_id, "terrain": terrain_id, "col": col, "row": row,
		"rotation": rotation, "height": height, "position": pos, "span": span})
	if node == null:
		return false
	node.position = pos
	node.rotation.y = -TAU * float(rotation) / 1024.0
	_parent.add_child(node)
	plugin_models.append(node)
	return true


## A plugin piece's model (TrackRegistry: model) on its anchor tile, placed as _plugin_model places
## one; false when the tile has no piece or the piece no model.
func _piece_model(id: int, terrain_id: int, col: int, row: int, rotation: int, height: float, span: int) -> bool:
	var p := pieces.anchored(col, row)
	var make: Variant = p["spec"].get("model") if not p.is_empty() else null
	if not (make is Callable) or not (make as Callable).is_valid():
		return false
	var x := col + 0.5 + (0.5 if span & 2 else 0.0)
	var z := row + 0.5 - (0.5 if span & 1 else 0.0)
	var pos := Vector3(x * TILE, height * ShapeMesh.SCALE, -z * TILE)
	var info := {"plugin": p["tile"]["plugin"], "piece": p["tile"]["piece"], "stand_in": p["tile"]["stand_in"], "id": id,
		"track_id": item_at(col, row), "terrain": terrain_id, "col": col, "row": row, "rotation": rotation, "height": height,
		"position": pos, "span": span}
	info.make_read_only()
	var node: Variant = (make as Callable).call(info)
	if not (node is Node3D):
		push_warning("[%s] track piece %s: its model made no Node3D; the stand-in drawn." % [p["tile"]["plugin"], p["tile"]["piece"]])
		if node is Node:
			(node as Node).free()
		return false
	var n := node as Node3D
	n.position = pos
	n.rotation.y = -TAU * float(rotation) / 1024.0
	_parent.add_child(n)
	plugin_models.append(n)
	return true


## Overlay indexes at or past the end of the element table address the terrain
## objects, which follow it in the original's memory.
func _overlay_object(index: int) -> Array:
	if index < TrackObjects.TABLE.size():
		return TrackObjects.TABLE[index]
	var terrain: Array = TrackObjects.TERRAIN[index - TrackObjects.TABLE.size()]
	return [terrain[0], terrain[1], 0, 0, 0, 0]


## Elevated land under an element, one block per tile it covers.
func _build_hill_base(span: int, col: int, row: int) -> void:
	for dc in (2 if span & 2 else 1):
		for dr in (2 if span & 1 else 1):
			place("high", 0, 0, col + dc + 0.5, row - dr + 0.5, HILL_HEIGHT)


func _add_object(obj: Array, col: int, row: int, height: float) -> void:
	# Multi-tile elements cover the tile to the east and the next lower row,
	# so they are centered on the shared tile corner.
	var span: int = obj[4]
	var x := col + 0.5
	var z := row + 0.5
	if span & 2:
		x += 0.5
	if span & 1:
		z -= 0.5
	var node := place(obj[0], maxi(obj[3], 0), obj[1], x, z, height, span != 0)
	if obj[3] < 0 and node != null:
		_animated.append(placed[-1])


## Places a shape at tile coordinates (tile units; +row is north) and a height
## in original units. `unk` is the shape's ts_unk for its lines' view sectors (0: 0x400 for a
## multi-tile element, else 0x800, as frame.c sets it).
func place(shape_name: String, paint: int, rotation: int, tile_x: float, tile_row: float, height: float, multi_tile := false, unk := 0) -> MeshInstance3D:
	var mesh := _meshes.get_mesh(shape_name, paint)
	if mesh == null:
		return null
	var node := MeshInstance3D.new()
	node.mesh = mesh
	node.position = Vector3(tile_x * TILE, height * ShapeMesh.SCALE, -tile_row * TILE)
	node.rotation.y = -TAU * float(rotation) / 1024.0
	_parent.add_child(node)
	var groups := []
	for mask in _meshes.line_masks(shape_name):
		var lines := MeshInstance3D.new()
		lines.mesh = _meshes.line_mesh(shape_name, paint, mask)
		node.add_child(lines)
		groups.append([mask, lines])
	placed.append({"node": node, "name": shape_name, "rotation": rotation, "unk": unk if unk != 0 else (0x400 if multi_tile else 0x800), "groups": groups, "sector": -2})
	return node


## Sets every animated element to the paint for the current game frame.
func update_animated(frame: int) -> void:
	var paint: int = ANIMATED_PAINT[frame & 0xF]
	if paint == _shown_paint:
		return
	_shown_paint = paint
	for entry in _animated:
		entry.node.mesh = _meshes.get_mesh(entry.name, paint)
		entry.sector = -2
		for group in entry.groups:
			group[1].mesh = _meshes.line_mesh(entry.name, paint, group[0])


## The view sector of each placed shape (transformed_shape_op): beyond 2 * unk from the camera only
## the lines whose cull mask has its bit show, closer all; its polygons get it for their cull2 test
## (TrackMesh.SHADER_CODE), -1 when near.
func update_view_sectors(camera: Camera3D) -> void:
	var view := camera.global_transform
	var eye := Vector3(view.origin.x, view.origin.y, -view.origin.z) / ShapeMesh.SCALE
	var right := Vector3(view.basis.x.x, view.basis.x.y, -view.basis.x.z)
	var forward := Vector3(-view.basis.z.x, -view.basis.z.y, view.basis.z.z)
	for object in placed:
		var p: Vector3 = object.node.position
		var relative := Vector3(p.x, p.y, -p.z) / ShapeMesh.SCALE - eye
		var limit: int = object.unk * 2
		var in_object: Vector3 = (Basis(Vector3.UP, -TAU * float(object.rotation) / 1024.0) * forward * 4096.0).floor()
		var sector := -1
		if (in_object.y <= 0.0 or relative.y >= 0.0) and (limit <= absf(relative.dot(right)) or limit <= absf(relative.dot(forward))):
			sector = _view_sector(in_object)
		var mask := 0xFFFFFFFF if sector < 0 else 0x80000000 >> sector
		for group in object.groups:
			group[1].visible = (group[0] & mask) != 0
		if sector != object.sector:
			object.sector = sector
			var node: MeshInstance3D = object.node
			for i in node.mesh.get_surface_count():
				node.set_surface_override_material(i, _meshes.sector_material(node.mesh.surface_get_material(i), sector))


## vector_op_unk2: the 0-31 sector a view direction falls in.
func _view_sector(v: Vector3) -> int:
	var x := int(v.x)
	var y := int(v.y)
	var z := int(v.z)
	if BtoVm.polar_radius(absi(x), absi(z)) < absi(y):
		if y < 0:
			return 0x1E
		if y > 0:
			return 0x1F
	var angle := -BtoVm.polar_angle(z, -x)
	if angle < 0:
		angle += 0x400
	return (0x0F if y > 0 else 0) + (((angle << 4) - angle) >> 10)


func build_labels() -> void:
	for row in Track.SIZE:
		for col in Track.SIZE:
			var t := terrain_at(col, row)
			if t != 0 and t < TrackObjects.TERRAIN.size():
				var tl := Label3D.new()
				tl.text = "T%02X %s" % [t, TrackObjects.TERRAIN[t][0]]
				tl.billboard = BaseMaterial3D.BILLBOARD_ENABLED
				tl.no_depth_test = true
				tl.pixel_size = 0.03
				tl.font_size = 48
				tl.outline_size = 12
				tl.modulate = Color(1, 1, 0.4)
				tl.position = Vector3((col + 0.5) * TILE, 10.0, -(row + 0.5) * TILE)
				_parent.add_child(tl)
			var id := item_at(col, row)
			if id == 0 or id >= FILLER_MIN or id >= TrackObjects.TABLE.size():
				continue
			var obj: Array = TrackObjects.TABLE[id]
			var label := Label3D.new()
			label.text = "%02X %s" % [id, obj[0]]
			label.billboard = BaseMaterial3D.BILLBOARD_ENABLED
			label.no_depth_test = true
			label.fixed_size = false
			label.pixel_size = 0.03
			label.font_size = 48
			label.outline_size = 12
			var x := col + 0.5 + (0.5 if obj[4] & 2 else 0.0)
			var z := row + 0.5 - (0.5 if obj[4] & 1 else 0.0)
			label.position = Vector3(x * TILE, 14.0, -z * TILE)
			_parent.add_child(label)


## The warning signs track_setup placed; frame.c draws element 212 + type there.
func build_signs(signs: Array[Dictionary]) -> void:
	for sign_data in signs:
		var node := MeshInstance3D.new()
		node.mesh = _meshes.get_mesh(TrackObjects.TABLE[212 + sign_data.type][0], 0)
		node.position = Vector3(sign_data.pos.x, sign_data.pos.y, -sign_data.pos.z) * ShapeMesh.SCALE
		node.rotation.y = -TAU * float(sign_data.rotation) / 1024.0
		_parent.add_child(node)
		_sign_nodes.append(node)


## A sign that was hit (CarSim.signs_hit) is not drawn.
func update_signs(signs_hit: Array[bool]) -> void:
	for i in _sign_nodes.size():
		_sign_nodes[i].visible = not signs_hit[i]
