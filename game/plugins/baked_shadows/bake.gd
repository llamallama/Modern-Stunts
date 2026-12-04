extends RefCounted
## The standing track's shadows, worked out once per track on the CPU: each
## face's shadowed parts as decals, and every caster for near_casters.gd.

## Design choice: the casters' grid cell across the sun's rays, world units.
const CELL := 2.0
## A triangle edge-on to the sun covers no area in its view: below this
## (square world units) it is left out.
const MIN_AREA := 1e-8
## A caster's part within this of a face's plane (world units) lies on the
## face, so it casts nothing there; the face itself is one such caster.
const PLANE_EPS := 1e-3
## A face turned this little to the sun (the cosine) is all shadow colour
## already (stage.gd), so it gets no decals.
const MIN_FACING := 1e-3
## Decal sets: the shadows of what always stands, of each sign, and of each
## pose of the animated elements.
const STANDING := "standing"
const SIGN := "sign_%d"
const POSE := "pose_%d"

## Each caster triangle's corners in sun space (x, y across the rays, z
## towards the sun), three in a row, with its sign slot and pose.
var corners := PackedVector3Array()
## Sign index + 1, 0 for a caster that is no sign.
var slots := PackedInt32Array()
## The paint of the pose an animated element casts in, -1 for every pose.
var poses := PackedInt32Array()
## The grid across the rays: lowest corner, columns and rows, and per cell
## the triangles whose box touches it.
var grid_origin := Vector2.ZERO
var grid_size := Vector2i.ZERO
var cells: Array[PackedInt32Array] = []
## Decal set id -> its decals, as views.add_track_decals takes them.
var sets := {}

var _axes: Basis
var _shade: Callable
## Per triangle, the last face that took it as a candidate.
var _seen := PackedInt32Array()
var _face_count := 0


## From the frame's track_drawings; `axes` as stage.sun_axes, `shade` gives
## a palette colour's shadow colour.
func _init(drawings: Array, axes: Basis, shade: Callable) -> void:
	_axes = axes
	_shade = shade
	if drawings.is_empty():
		return  # from_data fills it
	_add_casters(drawings)
	_build_grid()
	_seen.resize(slots.size())
	_seen.fill(-1)
	for index in drawings.size():
		_add_face_decals(drawings, index)
	_add_ground_decals()


## The data that `from_data` takes back, for the plugin's cache.
func to_data() -> Dictionary:
	return {"corners": corners, "slots": slots, "poses": poses, "grid_origin": grid_origin,
		"grid_size": grid_size, "cells": cells, "sets": sets}


static func from_data(script: GDScript, data: Dictionary) -> RefCounted:
	var out: RefCounted = script.new([], Basis.IDENTITY, Callable())
	out.corners = data["corners"]
	out.slots = data["slots"]
	out.poses = data["poses"]
	out.grid_origin = data["grid_origin"]
	out.grid_size = data["grid_size"]
	out.cells.assign(data["cells"])
	out.sets = data["sets"]
	return out


## The set that a caster's decals go in.
static func set_of(slot: int, pose: int) -> String:
	if slot > 0:
		return SIGN % (slot - 1)
	return POSE % pose if pose >= 0 else STANDING


## The cell of the grid holding `at` (across the rays), clamped to the grid.
func cell_at(at: Vector2) -> Vector2i:
	var cell := Vector2i(((at - grid_origin) / CELL).floor())
	return cell.clamp(Vector2i.ZERO, grid_size - Vector2i.ONE)


## Polygons cast unless they are z-bias markings, which lie on a face that
## casts, or not drawn.
static func casts(prim: Dictionary, paint: int) -> bool:
	return receives(prim, paint) and not prim.flags & StuntsShape.PRIM_FLAG_ZBIAS


## The faces the track draws (TrackMesh), which can take decals.
static func receives(prim: Dictionary, paint: int) -> bool:
	return StuntsShape.is_polygon(prim.type) and prim.indices.size() >= 3 \
		and not ShapeMesh.is_see_through(TrackMesh.material_of(prim, paint))


func _add_casters(drawings: Array) -> void:
	var all_poses := []
	for paint: int in TrackScenery.ANIMATED_PAINT:
		if not paint in all_poses:
			all_poses.append(paint)
	for drawing: Dictionary in drawings:
		var shape: StuntsShape = drawing["shape"]
		if shape == null:
			continue
		# an animated element casts each pose apart
		for paint: int in all_poses if drawing["animated"] else [drawing["paint"]]:
			var pose: int = paint if drawing["animated"] else -1
			for prim in shape.prims:
				if casts(prim, paint):
					_add_caster(_corners(shape, prim), drawing["transform"], drawing["sign"] + 1, pose)


## A polygon's triangles as the track draws them, from its corners in shape
## units, since TrackMesh.triangulate's tolerances are in those.
func _add_caster(shape_corners: PackedVector3Array, at: Transform3D, slot: int, pose: int) -> void:
	var poly := _in_sun(shape_corners, at)
	var triangles := TrackMesh.triangulate(shape_corners)
	for k in range(0, triangles.size(), 3):
		var a := poly[triangles[k]]
		var b := poly[triangles[k + 1]]
		var c := poly[triangles[k + 2]]
		if absf(Vector2(b.x - a.x, b.y - a.y).cross(Vector2(c.x - a.x, c.y - a.y))) * 0.5 < MIN_AREA:
			continue
		corners.append_array([a, b, c])
		slots.append(slot)
		poses.append(pose)


func _build_grid() -> void:
	var low := Vector2(INF, INF)
	var high := Vector2(-INF, -INF)
	for p in corners:
		low = low.min(Vector2(p.x, p.y))
		high = high.max(Vector2(p.x, p.y))
	if corners.is_empty():
		low = Vector2.ZERO
		high = Vector2.ZERO
	grid_origin = (low / CELL).floor() * CELL
	grid_size = Vector2i(((high - grid_origin) / CELL).floor()) + Vector2i.ONE
	cells.resize(grid_size.x * grid_size.y)
	for t in slots.size():
		var box := _box(t)
		var first := cell_at(box.position)
		var last := cell_at(box.end)
		for y in range(first.y, last.y + 1):
			for x in range(first.x, last.x + 1):
				cells[y * grid_size.x + x].append(t)


## Triangle `t`'s box across the rays.
func _box(t: int) -> Rect2:
	var a := corners[t * 3]
	var b := corners[t * 3 + 1]
	var c := corners[t * 3 + 2]
	var low := Vector2(minf(a.x, minf(b.x, c.x)), minf(a.y, minf(b.y, c.y)))
	var high := Vector2(maxf(a.x, maxf(b.x, c.x)), maxf(a.y, maxf(b.y, c.y)))
	return Rect2(low, high - low)


## Each face of drawing `index` that the sun lights gets its shadowed parts.
## Animated drawings change their faces as they turn, so they get none.
func _add_face_decals(drawings: Array, index: int) -> void:
	var drawing: Dictionary = drawings[index]
	var shape: StuntsShape = drawing["shape"]
	if shape == null or drawing["animated"]:
		return
	for prim_index in shape.prims.size():
		var prim: Dictionary = shape.prims[prim_index]
		if not receives(prim, drawing["paint"]):
			continue
		var corners := _corners(shape, prim)
		if prim.flags & StuntsShape.PRIM_FLAG_ZBIAS:
			corners = TrackMesh.snap_marking(shape, corners)
		var face := _in_sun(corners, drawing["transform"])
		var colour: Color = _shade.call(TrackMesh.material_of(prim, drawing["paint"]))
		var triangles := TrackMesh.triangulate(corners)
		for k in range(0, triangles.size(), 3):
			var triangle := PackedVector3Array([face[triangles[k]], face[triangles[k + 1]], face[triangles[k + 2]]])
			_add_shadows_on(triangle, index, prim_index, colour)


## The shadowed parts of `triangle` (sun space), one that drawing `index`'s
## face `prim_index` is drawn in (TrackMesh), if the sun lights it.
func _add_shadows_on(triangle: PackedVector3Array, index: int, prim_index: int, colour: Color) -> void:
	# the normal on the sun's side: the other side is all shadow colour
	var normal := Coplanar.poly_normal(triangle)
	if normal.z < 0.0:
		normal = -normal
	if normal.z < MIN_FACING:
		return
	var offset := normal.dot(triangle[0])
	var outline := PackedVector2Array()
	for p in triangle:
		outline.append(Vector2(p.x, p.y))
	var low := Vector2(INF, INF)
	var high := Vector2(-INF, -INF)
	for p in outline:
		low = low.min(p)
		high = high.max(p)
	var area := Rect2(low, high - low)
	_face_count += 1
	var parts := {}
	var first := cell_at(low)
	var last := cell_at(high)
	for y in range(first.y, last.y + 1):
		for x in range(first.x, last.x + 1):
			for t in cells[y * grid_size.x + x]:
				if _seen[t] == _face_count or not area.intersects(_box(t)):
					continue
				_seen[t] = _face_count
				var cast := _part_above(t, normal, offset)
				if cast.size() < 3:
					continue
				var set_id := set_of(slots[t], poses[t])
				if not parts.has(set_id):
					parts[set_id] = []
				# both convex, so each part is too: a decal is drawn as a fan
				parts[set_id].append_array(Geometry2D.intersect_polygons(outline, cast))
	for set_id: String in parts:
		for part in _merged(parts[set_id]):
			_add_decal(set_id, index, prim_index, _lift(part, normal, offset), colour)


## Convex `parts` merged wherever two make one convex polygon, for fewer
## decals.
static func _merged(parts: Array) -> Array[PackedVector2Array]:
	var out: Array[PackedVector2Array] = []
	for part: PackedVector2Array in parts:
		var current := part
		var i := 0
		while i < out.size():
			var merged := Geometry2D.merge_polygons(out[i], current)
			if merged.size() == 1 and _is_convex(merged[0]):
				current = merged[0]
				out.remove_at(i)
				i = 0
			else:
				i += 1
		out.append(current)
	return out


static func _is_convex(outline: PackedVector2Array) -> bool:
	var turn := 0.0
	for i in outline.size():
		var a := outline[i]
		var b := outline[(i + 1) % outline.size()]
		var c := outline[(i + 2) % outline.size()]
		var cross := (b - a).cross(c - b)
		if cross * turn < 0.0:
			return false
		if cross != 0.0:
			turn = cross
	return true


## The ground's shadows, which only show where no drawing covers the ground.
func _add_ground_decals() -> void:
	var up := _axes.transposed() * Vector3.UP
	var colour: Color = _shade.call(MaterialColors.GROUND)
	for t in slots.size():
		var cast := _part_above(t, up, 0.0)
		if cast.size() >= 3:
			_add_decal(set_of(slots[t], poses[t]), TrackDecals.GROUND, 0, _lift(cast, up, 0.0), colour)


## Triangle `t`'s part on the sun's side of the plane (normal . p = offset,
## the normal towards the sun), seen along the rays.
func _part_above(t: int, normal: Vector3, offset: float) -> PackedVector2Array:
	var out := PackedVector2Array()
	var heights := PackedFloat64Array()
	for k in 3:
		heights.append(normal.dot(corners[t * 3 + k]) - offset - PLANE_EPS)
	if heights[0] <= 0.0 and heights[1] <= 0.0 and heights[2] <= 0.0:
		return out
	for k in 3:
		var p := corners[t * 3 + k]
		var q := corners[t * 3 + (k + 1) % 3]
		var hp := heights[k]
		var hq := heights[(k + 1) % 3]
		if hp >= 0.0:
			out.append(Vector2(p.x, p.y))
		if (hp >= 0.0) != (hq >= 0.0):
			var cut := p.lerp(q, hp / (hp - hq))
			out.append(Vector2(cut.x, cut.y))
	return out


## `piece` (across the rays) on the plane, in the scene.
func _lift(piece: PackedVector2Array, normal: Vector3, offset: float) -> PackedVector3Array:
	var out := PackedVector3Array()
	for p in piece:
		var depth := (offset - normal.x * p.x - normal.y * p.y) / normal.z
		out.append(_axes * Vector3(p.x, p.y, depth))
	return out


func _add_decal(set_id: String, index: int, face: int, polygon: PackedVector3Array, colour: Color) -> void:
	if not sets.has(set_id):
		sets[set_id] = []
	sets[set_id].append({"drawing": index, "face": face, "polygon": polygon, "colour": colour})


## A primitive's corners in shape units.
static func _corners(shape: StuntsShape, prim: Dictionary) -> PackedVector3Array:
	var out := PackedVector3Array()
	for i in prim.indices:
		out.append(shape.verts[i])
	return out


## Corners in shape units, placed by `at`, in sun space.
func _in_sun(shape_corners: PackedVector3Array, at: Transform3D) -> PackedVector3Array:
	var poly := PackedVector3Array()
	for v in shape_corners:
		poly.append(at * (Vector3(v.x, v.y, -v.z) * ShapeMesh.SCALE))
	return Transform3D(_axes.transposed(), Vector3.ZERO) * poly

