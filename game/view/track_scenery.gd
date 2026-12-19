class_name TrackScenery
extends RefCounted
## The track's shapes: terrain, fences, elements, signs; animated paints, view
## sectors. Rows count north from 0; the terrain grid is stored row 29 first.

const TILE := 10.24
## Terrain byte 6, in original units.
const HILL_HEIGHT := 450.0
## Item bytes 0xFD-0xFF only reserve the tiles of a multi-tile element.
const FILLER_MIN := 0xFD
## byte_3C0C6: animated elements' paint per game frame (mod 16).
const ANIMATED_PAINT := [0, 0, 0, 0, 1, 1, 1, 1, 2, 2, 2, 2, 3, 3, 3, 3]
## A near drawing's sector, and the rotation index in its batches' ids.
const NEAR := -1
## DOWN: the camera looks down or level. UP: it looks up, and drawings below
## the eye stay near. Each drawing keeps a near or far state for both looks.
enum Look { DOWN, UP }

var track: Track
var _parent: Node3D
var _meshes: TrackMesh
var _batches: TrackBatches
## Plugins' decals on the drawings and the ground (views.add_track_decals).
var decals: TrackDecals
var _sign_batches: TrackBatches
var _sign_shapes := PackedStringArray()
var _sign_places: Array[Transform3D] = []
var _signs_standing: Array[bool] = []
## How many times a sign has fallen or stood up again.
var changes := 0
## `placed` indexes of paint -1 elements (windmill, highway lights, Joe's neon).
var _animated := PackedInt32Array()
## The paint the animated elements show now (ANIMATED_PAINT).
var shown_paint := 0
## {name, paint, transform, floats, surfaces, lines: [[mask, mesh]], shown,
## batched: per Look, [batch ids]}; the arrays below follow its indexes.
var placed: Array[Dictionary] = []
## Per placed drawing: its position in original units, 2 * ts_unk, its
## rotation's index in _rotations, and per Look whether it is far (1) or near.
var _positions := PackedVector3Array()
var _limits := PackedInt32Array()
var _rotation_index := PackedInt32Array()
var _far: Array[PackedByteArray] = []
## The distinct rotations of the placed drawings, and each one's turn.
var _rotations := PackedInt32Array()
var _turns: Array[Basis] = []
## Per look, per rotation index: its far drawings' view sector (NEAR before
## the first). Per rotation index: its far batches' polygon meshes, and its far
## line meshes -> their masks.
var _far_sectors: Array[PackedInt32Array] = []
var _far_polygons: Array[Dictionary] = []
var _far_lines: Array[Dictionary] = []
## Plugin models get no view sectors or animated paint (not in `placed`).
var models: ViewRegistry
## Null without plugin pieces.
var pieces: PieceMap
## Row * Track.SIZE + col -> [{transform, shape_name, paint}] of that tile's
## element.
var _drawings := {}


func _init(parent: Node3D) -> void:
	_parent = parent
	for look: int in Look.values():
		_far.append(PackedByteArray())
		_far_sectors.append(PackedInt32Array())
	_batches = TrackBatches.new(parent, Look.size())
	_sign_batches = TrackBatches.new(parent)
	decals = TrackDecals.new(parent, self)


func setup(track_data: Track, meshes: TrackMesh) -> void:
	track = track_data
	_meshes = meshes


func build() -> void:
	_build_terrain()
	_build_fences()
	_build_items()
	_batches.flush()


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
			# elements on elevated land and slopes bring their own base
			if item_at(col, row) != 0 and (t == 6 or (t >= 7 and t <= 10)):
				continue
			var entry: Array = TrackObjects.TERRAIN[t]
			if _plugin_model(true, t, t, t, col, row, entry[1], HILL_HEIGHT if t == 6 else 0.0, 0):
				continue
			place(entry[0], 0, entry[1], col + 0.5, row + 0.5, HILL_HEIGHT if t == 6 else 0.0, false, 0, TrackMesh.Part.TERRAIN)


## seg003 "Draw the fence" at detail 0: word_3C0D6, the rotation per
## fence_TrkObjCodes[di] (even 214 fenc, odd 215 cfen, the corner).
const FENCE_ROTATION := [0, 0, 256, 256, 512, 512, 768, 768]
## The fence's two shapes are the fence part wherever they stand.
const FENCE_SHAPES := ["fenc", "cfen"]


func _build_fences() -> void:
	var last := Track.SIZE - 1
	for row in Track.SIZE:
		for col in Track.SIZE:
			# the original's tile_south counts from the north edge, our row from the south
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
			place(entry[0], 0, FENCE_ROTATION[di], col + 0.5, row + 0.5, 0.0, false, 0, TrackMesh.Part.FENCE)


## update_frame (seg003 loc_1A774): an element on a slope (terrain 7-10) is
## drawn as subst_hillroad_track makes it; that tile's terrain is not drawn.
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
			var piece := pieces.anchored(col, row) if pieces != null else {}
			if _plugin_model(false, id, item_at(col, row), terrain, col, row, obj[1], height, obj[4], piece):
				continue  # the plugin's model replaces the element and its overlay
			var tiles := _element_tiles(obj[4], col, row)
			_add_object(obj, col, row, height, tiles)
			var overlay: int = obj[2]
			if overlay != 0:
				# e.g. a road under the finish line; same height, or seams show
				_add_object(_overlay_object(overlay), col, row, height, tiles)


## False when no plugin has a model. On a plugin piece's anchor its piece_model
## comes first, then the stand-in's model.
func _plugin_model(terrain: bool, id: int, track_id: int, terrain_id: int, col: int, row: int, rotation: int, height: float, span: int, piece := {}) -> bool:
	if models == null or not models.has_models():
		return false
	var x := col + 0.5 + (0.5 if span & 2 else 0.0)
	var z := row + 0.5 - (0.5 if span & 1 else 0.0)
	var pos := Vector3(x * TILE, height * ShapeMesh.SCALE, -z * TILE)
	var info := {"id": id, "track_id": track_id, "terrain": terrain_id, "col": col, "row": row,
		"rotation": rotation, "height": height, "position": pos, "span": span}
	var node: Node3D = null
	if not piece.is_empty():
		var tile: Dictionary = piece["tile"]
		info.merge({"plugin": tile["plugin"], "piece": tile["piece"], "stand_in": tile["stand_in"]})
		node = models.piece_model(TrackRegistry.key(str(tile["plugin"]), str(tile["piece"])), info.duplicate())
	if node == null:
		node = models.model(terrain, id, info)
	if node == null:
		return false
	node.position = pos
	node.rotation.y = -TAU * float(rotation) / 1024.0
	_parent.add_child(node)
	return true


## Indexes past the element table address the terrain objects that follow it.
func _overlay_object(index: int) -> Array:
	if index < TrackObjects.TABLE.size():
		return TrackObjects.TABLE[index]
	var terrain: Array = TrackObjects.TERRAIN[index - TrackObjects.TABLE.size()]
	return [terrain[0], terrain[1], 0, 0, 0, 0]


func _build_hill_base(span: int, col: int, row: int) -> void:
	for dc in (2 if span & 2 else 1):
		for dr in (2 if span & 1 else 1):
			place("high", 0, 0, col + dc + 0.5, row - dr + 0.5, HILL_HEIGHT, false, 0, TrackMesh.Part.TERRAIN)


## The tiles a span covers: the anchor, the one east and the row south.
func _element_tiles(span: int, col: int, row: int) -> Array[Vector2i]:
	var tiles: Array[Vector2i] = []
	for dc in (2 if span & 2 else 1):
		for dr in (2 if span & 1 else 1):
			tiles.append(Vector2i(col + dc, row - dr))
	return tiles


## Every drawing placed: terrain, fences, elements and signs, as {transform,
## shape_name, paint, animated, sign}; `sign`: the sign's index, else -1.
func drawings() -> Array[Dictionary]:
	var out: Array[Dictionary] = []
	for index in placed.size():
		var entry := placed[index]
		out.append({"transform": entry.transform, "shape_name": entry.name, "paint": entry.paint, "animated": index in _animated, "sign": -1})
	for i in _sign_shapes.size():
		out.append({"transform": _sign_places[i], "shape_name": _sign_shapes[i], "paint": 0, "animated": false, "sign": i})
	return out


## How the view culls drawing `index` (as in drawings), for its decals: far
## looking down, far looking up, drawn (each 0 or 1), its rotation's index.
func decal_state(index: int) -> Vector4i:
	if index >= placed.size():
		return Vector4i(0, 0, int(_signs_standing[index - placed.size()]), 0)
	return Vector4i(_far[Look.DOWN][index], _far[Look.UP][index], int(placed[index].shown), _rotation_index[index])


func rotation_count() -> int:
	return _rotations.size()


## The view sector rotation r's far drawings cull for in `look`, NEAR before
## the first.
func far_sector(r: int, look: int) -> int:
	return _far_sectors[look][r]


func meshes() -> TrackMesh:
	return _meshes


## The original's drawings of the element on a tile and its overlay, as
## read-only {transform, shape_name, paint}; [] for none or a plugin's model.
func tile_drawings(col: int, row: int) -> Array:
	return _drawings.get(row * Track.SIZE + col, [])


## Per sign, by its index in drawings: whether it stands now.
func signs_standing() -> Array[bool]:
	return _signs_standing.duplicate()


func _add_object(obj: Array, col: int, row: int, height: float, tiles: Array[Vector2i] = []) -> void:
	# multi-tile elements cover the tile east and the row south: centred on the
	# shared corner
	var span: int = obj[4]
	var x := col + 0.5
	var z := row + 0.5
	if span & 2:
		x += 0.5
	if span & 1:
		z -= 0.5
	var index := place(obj[0], maxi(obj[3], 0), obj[1], x, z, height, span != 0, 0, TrackMesh.Part.FENCE if obj[0] in FENCE_SHAPES else TrackMesh.Part.ELEMENT)
	if index < 0:
		return
	if obj[3] < 0:
		_animated.append(index)
	var drawing := {"transform": placed[index].transform, "shape_name": obj[0], "paint": maxi(obj[3], 0)}
	drawing.make_read_only()
	for tile in tiles:
		if tile.x < 0 or tile.x >= Track.SIZE or tile.y < 0 or tile.y >= Track.SIZE:
			continue  # off the grid, its key would be another tile's
		var key := tile.y * Track.SIZE + tile.x
		if not _drawings.has(key):
			_drawings[key] = []
		_drawings[key].append(drawing)


## Height in original units; `unk`: ts_unk, 0 for frame.c's 0x400 (multi-tile)
## or 0x800; `part` the track part it is (TrackMesh.Part). -1 without
## polygons, else its index; it shows at the next flush.
func place(shape_name: String, paint: int, rotation: int, tile_x: float, tile_row: float, height: float, multi_tile := false, unk := 0, part := TrackMesh.Part.OTHER) -> int:
	var surfaces := _meshes.surface_meshes(shape_name, paint, part)
	if surfaces.is_empty():
		return -1
	var p := Vector3(tile_x * TILE, height * ShapeMesh.SCALE, -tile_row * TILE)
	var at := Transform3D(Basis.from_euler(Vector3(0.0, -TAU * float(rotation) / 1024.0, 0.0)), p)
	placed.append({"name": shape_name, "paint": paint, "part": part, "transform": at,
		"floats": TrackBatches.floats_of(at), "surfaces": surfaces,
		"lines": _line_meshes(shape_name, paint), "shown": true,
		"batched": Look.values().map(func(_look: int) -> Array: return [])})
	_positions.append(Vector3(p.x, p.y, -p.z) / ShapeMesh.SCALE)
	_limits.append(2 * (unk if unk != 0 else (0x400 if multi_tile else 0x800)))
	if not _rotations.has(rotation):
		_rotations.append(rotation)
		_turns.append(Basis(Vector3.UP, -TAU * float(rotation) / 1024.0))
		for sectors in _far_sectors:
			sectors.append(NEAR)
		_far_polygons.append({})
		_far_lines.append({})
	_rotation_index.append(_rotations.find(rotation))
	var index := placed.size() - 1
	for look: int in Look.values():
		_far[look].append(0)
		_batch(index, look)
	return index


func _line_meshes(shape_name: String, paint: int) -> Array:
	var lines := []
	for mask in _meshes.line_masks(shape_name):
		lines.append([mask, _meshes.line_mesh(shape_name, paint, mask)])
	return lines


## Frees every batch's node and forgets every drawing and sign.
func clear() -> void:
	_batches.clear()
	_sign_batches.clear()
	decals.clear()
	placed.clear()
	_animated.clear()
	_positions.clear()
	_limits.clear()
	_rotation_index.clear()
	for far in _far:
		far.clear()
	_rotations.clear()
	_turns.clear()
	for sectors in _far_sectors:
		sectors.clear()
	_far_polygons.clear()
	_far_lines.clear()
	_drawings.clear()
	_sign_shapes.clear()
	_sign_places.clear()
	_signs_standing.clear()


## Puts drawing `index` in the batches of its rotation when far in `look`, else
## in the near ones. A far batch made here takes its rotation's sector.
func _batch(index: int, look: int) -> void:
	var entry := placed[index]
	var batched: Array = entry.batched[look]
	var far := _far[look][index] == 1
	var r := _rotation_index[index] if far else NEAR
	for mesh: ArrayMesh in entry.surfaces:
		var id := [mesh, r]
		if _batches.add(id, mesh, index, entry.floats, look) and far:
			_far_polygons[r][mesh] = true
			var base := mesh.surface_get_material(0)
			_batches.set_materials(id, _far_sectors.map(func(sectors: PackedInt32Array) -> Material:
				return _meshes.sector_material(base, sectors[r])))
		batched.append(id)
	for group: Array in entry.lines:
		var id := [group[1], r]
		if _batches.add(id, group[1], index, entry.floats, look):
			if far:
				_far_lines[r][group[1]] = group[0]
			var mask: int = group[0]
			_batches.set_shown_looks(id, _far_sectors.map(func(sectors: PackedInt32Array) -> bool:
				return _line_shown(mask, sectors[r] if far else NEAR)))
		batched.append(id)


func _unbatch(index: int, look: int) -> void:
	var batched: Array = placed[index].batched[look]
	for id: Array in batched:
		_batches.remove(id, index, look)
	batched.clear()


## A line group shows near, and far when its mask has the sector's bit.
static func _line_shown(mask: int, sector: int) -> bool:
	return (mask & (0xFFFFFFFF if sector == NEAR else 0x80000000 >> sector)) != 0


## Gives rotation r's far batches in `look` the materials and lines of
## `sector`.
func _set_far_sector(r: int, sector: int, look: int) -> void:
	if sector == _far_sectors[look][r]:
		return
	_far_sectors[look][r] = sector
	decals.set_sector(r, sector, look)
	for mesh: ArrayMesh in _far_polygons[r]:
		_batches.set_material([mesh, r], _meshes.sector_material(mesh.surface_get_material(0), sector), look)
	var lines: Dictionary = _far_lines[r]
	for mesh: ArrayMesh in lines:
		_batches.set_shown([mesh, r], _line_shown(lines[mesh], sector), look)


func update_animated(frame: int) -> void:
	var paint: int = ANIMATED_PAINT[frame & 0xF]
	if paint == shown_paint:
		return
	shown_paint = paint
	for index in _animated:
		var entry := placed[index]
		for look: int in Look.values():
			_unbatch(index, look)
		var surfaces := _meshes.surface_meshes(entry.name, paint, entry.part)
		entry.lines = _line_meshes(entry.name, paint)
		entry.shown = not surfaces.is_empty()
		if entry.shown:
			entry.surfaces = surfaces
			for look: int in Look.values():
				_batch(index, look)
	_batches.flush()


## transformed_shape_op: beyond 2 * unk only lines with the sector's mask bit
## show; polygons get the sector (-1 near) for their cull2 test.
func update_view_sectors(camera: Camera3D) -> void:
	var view := camera.global_transform
	var eye := Vector3(view.origin.x, view.origin.y, -view.origin.z) / ShapeMesh.SCALE
	var right := Vector3(view.basis.x.x, view.basis.x.y, -view.basis.x.z)
	var forward := Vector3(-view.basis.z.x, -view.basis.z.y, view.basis.z.z)
	# per rotation, the camera's forward in the shape's frame gives the sector;
	# a turn about the vertical keeps its y, so the look is the same for all
	var look := Look.DOWN if floorf(forward.y * 4096.0) <= 0.0 else Look.UP
	for r in _rotations.size():
		_set_far_sector(r, _view_sector((_turns[r] * forward * 4096.0).floor()), look)
	var far_down := _far[Look.DOWN]
	var far_up := _far[Look.UP]
	for i in _positions.size():
		var relative := _positions[i] - eye
		var limit := _limits[i]
		var outside := limit <= absf(relative.dot(right)) or limit <= absf(relative.dot(forward))
		if int(outside) != far_down[i]:
			_move(i, Look.DOWN, outside)
		var above := relative.y >= 0.0
		if int(outside and above) != far_up[i]:
			_move(i, Look.UP, outside and above)
	_batches.show_look(look)
	_batches.flush()
	decals.show_look(look)
	decals.flush()


func _move(index: int, look: int, far: bool) -> void:
	_far[look][index] = int(far)
	_unbatch(index, look)
	if placed[index].shown:
		_batch(index, look)
	decals.moved(index)


## vector_op_unk2: the 0-31 sector of a view direction.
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


## frame.c draws element 212 + type where track_setup placed a sign, without
## its lines or view sectors.
func build_signs(signs: Array[Dictionary]) -> void:
	for sign_data in signs:
		var shape_name: String = TrackObjects.TABLE[212 + sign_data.type][0]
		var p := Vector3(sign_data.pos.x, sign_data.pos.y, -sign_data.pos.z) * ShapeMesh.SCALE
		_sign_places.append(Transform3D(Basis.from_euler(Vector3(0.0, -TAU * float(sign_data.rotation) / 1024.0, 0.0)), p))
		_sign_shapes.append(shape_name)
		_signs_standing.append(true)
		_batch_sign(_sign_shapes.size() - 1, true)
	_sign_batches.flush()


func update_signs(signs_hit: Array[bool]) -> void:
	for i in _sign_shapes.size():
		if _signs_standing[i] == signs_hit[i]:
			_signs_standing[i] = not signs_hit[i]
			_batch_sign(i, _signs_standing[i])
			decals.moved(placed.size() + i)
			changes += 1
	_sign_batches.flush()
	decals.flush()


func _batch_sign(index: int, standing: bool) -> void:
	var floats := TrackBatches.floats_of(_sign_places[index])
	for mesh: ArrayMesh in _meshes.surface_meshes(_sign_shapes[index], 0, TrackMesh.Part.SIGN):
		if standing:
			_sign_batches.add([mesh], mesh, index, floats)
		else:
			_sign_batches.remove([mesh], index)
