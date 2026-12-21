extends RefCounted
## The lines along a road's sides where it meets grass or water, and along the
## raised sides of banks and ramps, as views.add_track_decals takes them. Lengths are world units, 100 of the original's.

## The original's asphalt, dirt and ice roads. Design choice: the palette index
## of each one's line: white, tan and cyan.
const COLOURS := {19: 17, 25: 248, 28: 116}
## Design choice: a line's width, and how far it lies from the road's side.
const WIDTH := 0.11
const INSET := 0.10
## The flat ground, the lakes, and the greens of hills.
const GREEN := [16, 100, 101, 102, 103, 104, 105]

## Heights this close are level: pieces meet to within a few original units.
const LEVEL := 0.05
## The least upright part of a road face's normal. A steeper one is a wall.
const UPRIGHT := 0.5
## How far beside a side another road is looked for.
const BESIDE := 0.02
## A hill road's kerbs, with some room: grass past one is still beside the road.
const KERB_HEIGHT := 0.13
const KERB_WIDTH := 0.26
## Pieces reach up to this far past their tile, so two roads overlap there.
const OVERLAP := 0.12
## The shortest stretch that gets a line, and the farthest apart two vertices
## of one corner lie.
const SHORTEST := 0.1
const SAME_PLACE := 0.08
## A line that meets a face in less than this, an original unit of its length,
## only touches it.
const SLIVER := 0.01 * WIDTH
## Lines join up to a right angle: the least cosine between their directions.
const SHARPEST := -0.05

enum Kind { ROAD, GREEN, WALL }


## A polygon of the track, in the scene, and its outline seen from above.
class Face:
	var kind: Kind
	var material: int
	var drawing: int
	var index: int
	var corners: PackedVector3Array
	var outline: PackedVector2Array
	var plane: Plane

	func height(at: Vector2) -> float:
		return (plane.d - plane.normal.x * at.x - plane.normal.z * at.y) / plane.normal.y

	func place(at: Vector2) -> Vector3:
		return Vector3(at.x, height(at), at.y)


## One side of a road face, seen from above.
class RoadSide:
	var road: Face
	var from: Vector2
	var to: Vector2
	var along: Vector2
	var inward: Vector2
	## The faces near it.
	var near: Array[Face] = []


## An end of a line: its place on the road's side, and the line's two corners.
class End:
	var at: Vector2
	var inward: Vector2
	var material: int
	var joined := false
	var outer: Vector2
	var inner: Vector2

	func _init(side: RoadSide, place: Vector2) -> void:
		at = place
		inward = side.inward
		material = side.road.material
		_set_corners(at, inward)

	## Both ends take the corners where the two lines cross.
	func join(other: End) -> void:
		var middle := (at + other.at) / 2.0
		var between := (inward + other.inward).normalized()
		var across := between / between.dot(inward)
		for end: End in [self, other]:
			end.joined = true
			end._set_corners(middle, across)

	func _set_corners(from: Vector2, across: Vector2) -> void:
		outer = from + across * INSET
		inner = from + across * (INSET + WIDTH)


## As views.add_track_decals takes them.
var decals: Array[Dictionary] = []
var _palette: PackedColorArray
var _faces: Array[Face] = []
## A tile -> the indexes of the faces on it.
var _tiles := {}
## The lines, each [side, end, end], and a cell of SAME_PLACE -> the ends in it.
var _lines: Array[Array] = []
var _ends := {}


## From a frame's track_drawings and palette.
func _init(drawings: Array, palette: PackedColorArray) -> void:
	_palette = palette
	for drawing: int in drawings.size():
		# signs fall over
		if drawings[drawing]["shape"] != null and drawings[drawing]["sign"] < 0:
			_add_faces(drawings[drawing], drawing)
	for face in _faces:
		if face.kind == Kind.ROAD:
			_add_sides(face)
	for line in _lines:
		_paint(line[0], line[1], line[2])


func _add_faces(drawing: Dictionary, drawing_index: int) -> void:
	var shape: StuntsShape = drawing["shape"]
	for index: int in shape.prims.size():
		var prim: Dictionary = shape.prims[index]
		if not StuntsShape.is_polygon(prim.type) or prim.indices.size() < 3 or prim.flags & StuntsShape.PRIM_FLAG_ZBIAS:
			continue
		var face := Face.new()
		for i: int in prim.indices:
			var vertex: Vector3 = shape.verts[i]
			var corner: Vector3 = drawing["transform"] * (Vector3(vertex.x, vertex.y, -vertex.z) * ShapeMesh.SCALE)
			face.corners.append(corner)
			face.outline.append(Vector2(corner.x, corner.z))
		face.plane = Plane(Coplanar.poly_normal(face.corners), face.corners[0])
		face.material = TrackMesh.material_of(prim, drawing["paint"])
		face.kind = _kind(face)
		face.drawing = drawing_index
		face.index = index
		_faces.append(face)
		_put_on_tiles(face, _faces.size() - 1)


static func _kind(face: Face) -> Kind:
	if absf(face.plane.normal.y) >= UPRIGHT:
		if COLOURS.has(face.material):
			return Kind.ROAD
		if face.material in GREEN:
			return Kind.GREEN
	return Kind.WALL


func _put_on_tiles(face: Face, index: int) -> void:
	var box := Rect2(face.outline[0], Vector2.ZERO)
	for corner in face.outline:
		box = box.expand(corner)
	box = box.grow(KERB_WIDTH)
	var first := _tile(box.position)
	var last := _tile(box.end)
	for x in range(first.x, last.x + 1):
		for y in range(first.y, last.y + 1):
			_tiles.get_or_add(Vector2i(x, y), []).append(index)


static func _tile(at: Vector2) -> Vector2i:
	return Vector2i((at / TrackView.TILE).floor())


func _add_sides(road: Face) -> void:
	var outline := road.outline
	var area := _area(outline)
	for i in outline.size():
		var side := RoadSide.new()
		side.road = road
		side.from = outline[i]
		side.to = outline[(i + 1) % outline.size()]
		if side.from.distance_to(side.to) < SHORTEST or _is_road_end(side):
			continue
		side.along = side.from.direction_to(side.to)
		side.inward = side.along.orthogonal() * -signf(area)
		side.near = _near(side)
		for stretch in _open_stretches(side):
			if stretch.y - stretch.x >= SHORTEST and (_meets_green(side, stretch) or _is_held_up(side, stretch)):
				_add_line(side, side.from + side.along * stretch.x, side.from + side.along * stretch.y)


## The area of `outline`, negative when its corners run the other way round.
static func _area(outline: PackedVector2Array) -> float:
	var area := 0.0
	for i in outline.size():
		area += outline[i].cross(outline[(i + 1) % outline.size()]) / 2.0
	return area


## Whether the side lies along its tile's border, where the next piece starts.
static func _is_road_end(side: RoadSide) -> bool:
	for axis in 2:
		var border := roundf(side.from[axis] / TrackView.TILE) * TrackView.TILE
		if absf(side.from[axis] - border) < OVERLAP and absf(side.to[axis] - border) < OVERLAP:
			return true
	return false


func _near(side: RoadSide) -> Array[Face]:
	var indexes := {}
	for at: Vector2 in [side.from, (side.from + side.to) / 2.0, side.to]:
		for index: int in _tiles.get(_tile(at), []):
			indexes[index] = true
	var out: Array[Face] = []
	for index: int in indexes:
		if _faces[index] != side.road:
			out.append(_faces[index])
	return out


## The stretches of the side, each from x to y along it, that have no road beside
## them and no wall of the road's own piece that rises from them.
func _open_stretches(side: RoadSide) -> Array[Vector2]:
	var out: Array[Vector2] = [Vector2(0.0, side.from.distance_to(side.to))]
	var middle := (side.from + side.to) / 2.0
	var beside := PackedVector2Array([side.from - side.inward * BESIDE, side.to - side.inward * BESIDE])
	for face in side.near:
		if face.kind == Kind.GREEN or _is_kerb(face, side.road) or _hangs(face, side.road):
			continue
		# another piece's road carries on this side, and a tunnel's walls stand
		# over a plain road, which keeps its lines
		if face.drawing == side.road.drawing:
			for i in face.corners.size():
				out = _without(out, _shared(side, face.corners[i], face.corners[(i + 1) % face.corners.size()]))
		if face.kind == Kind.ROAD and absf(face.height(middle) - side.road.height(middle)) < LEVEL:
			for part in Geometry2D.intersect_polyline_with_polygon(beside, face.outline):
				var start := (part[0] - beside[0]).dot(side.along)
				var end := (part[-1] - beside[0]).dot(side.along)
				out = _without(out, Vector2(minf(start, end), maxf(start, end)))
	return out


## Whether `face` is part of a kerb: low, and not a ramp's see-through road.
static func _is_kerb(face: Face, road: Face) -> bool:
	if face.kind != Kind.WALL or MaterialColors.PATTERN[face.material] != 0:
		return false
	for corner in face.corners:
		if absf(corner.y - road.height(Vector2(corner.x, corner.z))) > KERB_HEIGHT:
			return false
	return true


## Whether `face` is a steep wall that reaches nowhere above `road`.
static func _hangs(face: Face, road: Face) -> bool:
	if face.kind != Kind.WALL or absf(face.plane.normal.y) >= UPRIGHT:
		return false
	for corner in face.corners:
		if corner.y > road.height(Vector2(corner.x, corner.z)) + LEVEL:
			return false
	return true


## The stretch of the side that the edge from `a` to `b` lies on, or none.
static func _shared(side: RoadSide, a: Vector3, b: Vector3) -> Vector2:
	var start := side.along.dot(Vector2(a.x, a.z) - side.from)
	var end := side.along.dot(Vector2(b.x, b.z) - side.from)
	if start > end:
		return _shared(side, b, a)
	var stretch := Vector2(maxf(start, 0.0), minf(end, side.from.distance_to(side.to)))
	if stretch.x >= stretch.y:
		return Vector2.ZERO
	for distance: float in [stretch.x, stretch.y]:
		var on_edge := a.lerp(b, (distance - start) / (end - start))
		if on_edge.distance_to(side.road.place(side.from + side.along * distance)) > LEVEL:
			return Vector2.ZERO
	return stretch


static func _without(stretches: Array[Vector2], cut: Vector2) -> Array[Vector2]:
	var out: Array[Vector2] = []
	for stretch in stretches:
		if cut.x >= cut.y or cut.y <= stretch.x or cut.x >= stretch.y:
			out.append(stretch)
			continue
		if cut.x > stretch.x:
			out.append(Vector2(stretch.x, cut.x))
		if cut.y < stretch.y:
			out.append(Vector2(cut.y, stretch.y))
	return out


## Whether grass or water lies beside both ends of the stretch, as high as the
## road. The ends are taken inside the overlap, past which the grass may end.
func _meets_green(side: RoadSide, stretch: Vector2) -> bool:
	var inside := minf(2.0 * OVERLAP, (stretch.y - stretch.x) / 4.0)
	for distance: float in [stretch.x + inside, stretch.y - inside]:
		if not _is_green_beside(side, side.from + side.along * distance):
			return false
	return true


## Whether the road slopes, as a bank or a ramp, and a wall below the stretch
## holds it up.
static func _is_held_up(side: RoadSide, stretch: Vector2) -> bool:
	var road := side.road
	if not _slopes(road):
		return false
	var middle := (stretch.x + stretch.y) / 2.0
	for face in side.near:
		if not _hangs(face, road):
			continue
		for i in face.corners.size():
			var shared := _shared(side, face.corners[i], face.corners[(i + 1) % face.corners.size()])
			if shared.x < middle and middle <= shared.y:
				return true
	return false


static func _slopes(road: Face) -> bool:
	for corner in road.corners:
		if absf(corner.y - road.corners[0].y) > LEVEL:
			return true
	return false


func _is_green_beside(side: RoadSide, at: Vector2) -> bool:
	var height := side.road.height(at)
	if absf(height) < LEVEL:
		return true  # the ground
	for face in side.near:
		if face.kind == Kind.GREEN and absf(face.height(at) - height) < LEVEL \
				and Geometry2D.is_point_in_polygon(at - side.inward * KERB_WIDTH, face.outline):
			return true
	return false


## The line along the side from `from` to `to`, joined to the lines that end
## where it ends.
func _add_line(side: RoadSide, from: Vector2, to: Vector2) -> void:
	var ends: Array[End] = [End.new(side, from), End.new(side, to)]
	for end in ends:
		var other := _end_to_join(end)
		if other != null:
			end.join(other)
	for end in ends:
		_ends.get_or_add(_cell(end.at), []).append(end)
	_lines.append([side, ends[0], ends[1]])


## The nearest free end at the place of `end`, or null.
func _end_to_join(end: End) -> End:
	var nearest: End = null
	var distance := SAME_PLACE
	var cell := _cell(end.at)
	for x in range(cell.x - 1, cell.x + 2):
		for y in range(cell.y - 1, cell.y + 2):
			for other: End in _ends.get(Vector2i(x, y), []):
				if other.joined or other.material != end.material or other.inward.dot(end.inward) < SHARPEST:
					continue
				if other.at.distance_to(end.at) < distance:
					nearest = other
					distance = other.at.distance_to(end.at)
	return nearest


static func _cell(at: Vector2) -> Vector2i:
	return Vector2i((at / SAME_PLACE).floor())


## A line as a decal on each of its piece's road faces that it lies on. The next
## piece's road has its own line.
func _paint(side: RoadSide, from: End, to: End) -> void:
	var strip := PackedVector2Array([from.outer, to.outer, to.inner, from.inner])
	for face: Face in side.near + [side.road]:
		if face.kind != Kind.ROAD or face.drawing != side.road.drawing or face.material != side.road.material:
			continue
		var on_face := Geometry2D.intersect_polygons(strip, face.outline)
		if on_face.is_empty() or absf(_area(on_face[0])) < SLIVER or absf(face.height(on_face[0][0]) - side.road.height(on_face[0][0])) > LEVEL:
			continue
		var polygon := PackedVector3Array()
		for corner in strip:
			polygon.append(face.place(corner))
		decals.append({"drawing": face.drawing, "face": face.index, "polygon": polygon, "colour": _palette[COLOURS[face.material]]})
