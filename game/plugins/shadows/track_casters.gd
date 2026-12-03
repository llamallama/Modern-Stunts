extends RefCounted
## The track's triangles as the sun sees them, sorted into a grid, as float
## textures for the stage's exact track shadow test (stage.gd).

## Design choice: the grid's cell across the sun's rays, in world units.
const CELL := 2.0
## A triangle edge-on to the sun covers no area in its view: below this
## (square world units) it is left out.
const MIN_AREA := 1e-8

var triangles: ImageTexture
var cells: ImageTexture
var refs: ImageTexture
var signs: ImageTexture
## (lowest x, lowest y, 1 / CELL, 0) and (columns, rows) across the rays.
var grid := Vector4.ZERO
var grid_size := Vector2.ZERO
## 12 floats a triangle, as the triangles texture holds them (_add_polygon).
var _data := PackedFloat32Array()
## Sign index + 1 -> its node; slot 0 is every drawing that is no sign.
var _sign_nodes := {}
## Texels per texture row (stage.gd ROW).
var _row := 1


## From the frame's track_drawings; `axes` x and y cross the rays, z points
## at the sun.
func _init(drawings: Array, axes: Basis, row: int) -> void:
	_row = row
	var boxes: Array[Rect2] = []
	var poses := []
	for paint: int in TrackScenery.ANIMATED_PAINT:
		if not paint in poses:
			poses.append(paint)
	for drawing: Dictionary in drawings:
		var slot: int = drawing["sign"] + 1
		if slot > 0:
			_sign_nodes[slot] = drawing["node"]
		var shape: StuntsShape = drawing["shape"]
		if shape == null:
			continue
		var at: Transform3D = (drawing["node"] as Node3D).global_transform
		# an animated element casts each pose, tagged with its paint + 1
		for paint: int in poses if drawing["animated"] else [drawing["paint"]]:
			var tag: int = paint + 1 if drawing["animated"] else 0
			for prim in shape.prims:
				if _casts(prim, paint):
					_add_polygon(shape, prim, at, axes, Vector2(slot, tag), _data, boxes)
	_build_grid(boxes)
	triangles = _texture(_data, 4, Image.FORMAT_RGBAF)
	_build_signs()


## Polygons cast unless they are z-bias markings, which lie on a face that
## casts, or a dither with no pixels (as TrackMesh leaves them out).
static func _casts(prim: Dictionary, paint: int) -> bool:
	if not StuntsShape.is_polygon(prim.type) or prim.flags & StuntsShape.PRIM_FLAG_ZBIAS:
		return false
	var materials: PackedByteArray = prim.materials
	var mat := materials[mini(paint, materials.size() - 1)] if materials.size() > 0 else 0
	return not ShapeMesh.is_see_through(mat)


## Each triangle as 3 texels: corners a and b, corner c with the sign slot
## and pose tag, and the plane (depth = p.x x + p.y y + p.z) along the rays.
static func _add_polygon(shape: StuntsShape, prim: Dictionary, at: Transform3D, axes: Basis, slot_tag: Vector2, data: PackedFloat32Array, boxes: Array[Rect2]) -> void:
	var poly := PackedVector3Array()
	for index in prim.indices:
		var v: Vector3 = shape.verts[index]
		var world := at * (Vector3(v.x, v.y, -v.z) * ShapeMesh.SCALE)
		poly.append(Vector3(world.dot(axes.x), world.dot(axes.y), world.dot(axes.z)))
	var corners := TrackMesh.triangulate(poly)
	for k in range(0, corners.size(), 3):
		var a := poly[corners[k]]
		var b := poly[corners[k + 1]]
		var c := poly[corners[k + 2]]
		var n := (b - a).cross(c - a)
		if absf(n.z) * 0.5 < MIN_AREA:
			continue
		var plane := Vector3(-n.x / n.z, -n.y / n.z, a.z + (n.x * a.x + n.y * a.y) / n.z)
		data.append_array([a.x, a.y, b.x, b.y, c.x, c.y, slot_tag.x, slot_tag.y, plane.x, plane.y, plane.z, 0.0])
		var low := Vector2(minf(a.x, minf(b.x, c.x)), minf(a.y, minf(b.y, c.y)))
		var high := Vector2(maxf(a.x, maxf(b.x, c.x)), maxf(a.y, maxf(b.y, c.y)))
		boxes.append(Rect2(low, high - low))


## Every triangle listed in each cell its box touches, with its plane, so the
## shader tests the depth before it reads the triangle; per cell its first
## list entry and its count.
func _build_grid(boxes: Array[Rect2]) -> void:
	var bounds := Rect2()
	for i in boxes.size():
		bounds = boxes[i] if i == 0 else bounds.merge(boxes[i])
	var origin := (bounds.position / CELL).floor() * CELL
	var columns := floori((bounds.end.x - origin.x) / CELL) + 1
	var rows := floori((bounds.end.y - origin.y) / CELL) + 1
	grid = Vector4(origin.x, origin.y, 1.0 / CELL, 0.0)
	grid_size = Vector2(columns, rows)
	var counts := PackedInt32Array()
	counts.resize(columns * rows)
	var spans: Array[Rect2i] = []
	for box in boxes:
		var low := Vector2i(((box.position - origin) / CELL).floor())
		var high := Vector2i(((box.end - origin) / CELL).floor())
		spans.append(Rect2i(low, high - low))
		for y in range(low.y, high.y + 1):
			for x in range(low.x, high.x + 1):
				counts[y * columns + x] += 1
	var starts := PackedInt32Array()
	starts.resize(counts.size())
	var cell_data := PackedFloat32Array()
	cell_data.resize(counts.size() * 2)
	var total := 0
	for i in counts.size():
		starts[i] = total
		cell_data[i * 2] = total
		cell_data[i * 2 + 1] = counts[i]
		total += counts[i]
	var list := PackedFloat32Array()
	list.resize(total * 4)
	var filled := PackedInt32Array()
	filled.resize(counts.size())
	for t in spans.size():
		var span := spans[t]
		for y in range(span.position.y, span.end.y + 1):
			for x in range(span.position.x, span.end.x + 1):
				var cell := y * columns + x
				var entry := (starts[cell] + filled[cell]) * 4
				list[entry] = t
				list[entry + 1] = _data[t * 12 + 8]
				list[entry + 2] = _data[t * 12 + 9]
				list[entry + 3] = _data[t * 12 + 10]
				filled[cell] += 1
	cells = _texture(cell_data, 2, Image.FORMAT_RGF)
	refs = _texture(list, 4, Image.FORMAT_RGBAF)


## Slot 0 always stands; each sign's slot stands while its node shows.
func _build_signs() -> void:
	var standing := PackedFloat32Array()
	standing.resize(_sign_nodes.size() + 1)
	standing[0] = 1.0
	for slot: int in _sign_nodes:
		standing[slot] = 1.0 if (_sign_nodes[slot] as Node3D).visible else 0.0
	var image := Image.create_from_data(standing.size(), 1, false, Image.FORMAT_RF, standing.to_byte_array())
	if signs == null:
		signs = ImageTexture.create_from_image(image)
	else:
		signs.update(image)


## Called when the frame's track_changes moves: a sign fell or stood up.
func update_signs() -> void:
	_build_signs()


func triangle_count() -> int:
	return _data.size() / 12


## Every triangle's three corners in turn, as (x, y, depth towards the sun).
func corners() -> PackedVector3Array:
	var out := PackedVector3Array()
	out.resize(triangle_count() * 3)
	for t in triangle_count():
		var at := t * 12
		for k in 3:
			var x := _data[at + k * 2]
			var y := _data[at + k * 2 + 1]
			out[t * 3 + k] = Vector3(x, y, _data[at + 8] * x + _data[at + 9] * y + _data[at + 10])
	return out


## Triangle `t`'s sign slot and pose tag (_init).
func slot_tag(t: int) -> Vector2i:
	return Vector2i(int(_data[t * 12 + 6]), int(_data[t * 12 + 7]))


## Whether sign slot `slot`'s triangles stand now; slot 0 always does.
func standing(slot: int) -> bool:
	return slot == 0 or (_sign_nodes[slot] as Node3D).visible


## `values` in rows of `_row` texels of `channels` floats each.
func _texture(values: PackedFloat32Array, channels: int, format: Image.Format) -> ImageTexture:
	var texels := maxi(values.size() / channels, 1)
	var rows := (texels + _row - 1) / _row
	var padded := values.duplicate()
	padded.resize(rows * _row * channels)
	var image := Image.create_from_data(_row, rows, false, format, padded.to_byte_array())
	return ImageTexture.create_from_image(image)
