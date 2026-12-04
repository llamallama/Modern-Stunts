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
					_add_caster(_in_sun(shape, prim, drawing["transform"]), drawing["sign"] + 1, pose)


func _add_caster(poly: PackedVector3Array, slot: int, pose: int) -> void:
	var triangles := TrackMesh.triangulate(poly)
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
	var parent := PackedVector3Array()
	for prim_index in shape.prims.size():
		var prim: Dictionary = shape.prims[prim_index]
		var marking: bool = prim.flags & StuntsShape.PRIM_FLAG_ZBIAS
		if StuntsShape.is_polygon(prim.type) and not marking:
			parent = _in_scene(shape, prim, drawing["transform"])
		if not receives(prim, drawing["paint"]):
			continue
		var scene := _in_scene(shape, prim, drawing["transform"])
		if marking:
			scene = _onto(scene, parent)
		var face := Transform3D(_axes.transposed(), Vector3.ZERO) * scene
		# the normal on the sun's side: the other side is all shadow colour
		var normal := Coplanar.poly_normal(face)
		if normal.z < 0.0:
			normal = -normal
		if normal.z < MIN_FACING:
			continue
		var colour: Color = _shade.call(TrackMesh.material_of(prim, drawing["paint"]))
		var outline := PackedVector2Array()
		for p in face:
			outline.append(Vector2(p.x, p.y))
		var low := Vector2(INF, INF)
		var high := Vector2(-INF, -INF)
		for p in outline:
			low = low.min(p)
			high = high.max(p)
		var area := Rect2(low, high - low)
		_face_count += 1
		var casts := {}
		var first := cell_at(low)
		var last := cell_at(high)
		for y in range(first.y, last.y + 1):
			for x in range(first.x, last.x + 1):
				for t in cells[y * grid_size.x + x]:
					if _seen[t] == _face_count or not area.intersects(_box(t)):
						continue
					_seen[t] = _face_count
					var cast := _part_above(t, normal, normal.dot(face[0]))
					if cast.size() < 3:
						continue
					var set_id := set_of(slots[t], poses[t])
					if not casts.has(set_id):
						casts[set_id] = []
					casts[set_id].append(cast)
		for set_id: String in casts:
			var parts := _shadow_parts(outline, _union(casts[set_id]))
			# a merged outline too thin to split: each cast on its own instead
			if parts.is_empty():
				parts = _shadow_parts(outline, casts[set_id])
			for part in parts:
				_add_decal(set_id, index, prim_index, _lift(part, normal, normal.dot(face[0])), colour)


## `shadows` on `outline` in convex parts; empty when one won't split.
static func _shadow_parts(outline: PackedVector2Array, shadows: Array) -> Array[PackedVector2Array]:
	var parts: Array[PackedVector2Array] = []
	for shadow: PackedVector2Array in shadows:
		for piece in Geometry2D.intersect_polygons(outline, shadow):
			var split := _convex_parts(piece)
			if split.is_empty():
				return []
			parts.append_array(split)
	return parts


## `piece` in convex parts, since a decal is drawn as a fan from its first
## corner: a concave one in triangles; empty when Godot can't split it.
static func _convex_parts(piece: PackedVector2Array) -> Array[PackedVector2Array]:
	var parts: Array[PackedVector2Array] = []
	if _is_convex(piece):
		parts.append(piece)
		return parts
	var corners := Geometry2D.triangulate_polygon(piece)
	for k in range(0, corners.size(), 3):
		parts.append(PackedVector2Array([piece[corners[k]], piece[corners[k + 1]], piece[corners[k + 2]]]))
	return parts


## `polygons` merged where they overlap or touch; a merge that would leave a
## hole keeps its two polygons apart, since a decal has no holes.
static func _union(polygons: Array) -> Array[PackedVector2Array]:
	var out: Array[PackedVector2Array] = []
	for polygon: PackedVector2Array in polygons:
		var current := polygon
		var i := 0
		while i < out.size():
			var merged := Geometry2D.merge_polygons(out[i], current)
			if merged.size() == 1:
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


## A primitive's corners in sun space.
func _in_sun(shape: StuntsShape, prim: Dictionary, at: Transform3D) -> PackedVector3Array:
	return Transform3D(_axes.transposed(), Vector3.ZERO) * _in_scene(shape, prim, at)


static func _in_scene(shape: StuntsShape, prim: Dictionary, at: Transform3D) -> PackedVector3Array:
	var poly := PackedVector3Array()
	for index in prim.indices:
		var v: Vector3 = shape.verts[index]
		poly.append(at * (Vector3(v.x, v.y, -v.z) * ShapeMesh.SCALE))
	return poly


## A marking's corners moved straight up or down onto the flat-ish face it
## marks, where the track draws it (TrackMesh._snap_marking).
static func _onto(marking: PackedVector3Array, face: PackedVector3Array) -> PackedVector3Array:
	var normal := Coplanar.poly_normal(face)
	if face.size() < 3 or absf(normal.y) < 0.5:
		return marking
	var out := PackedVector3Array()
	for v in marking:
		var dy := (normal.x * (v.x - face[0].x) + normal.z * (v.z - face[0].z)) / normal.y
		out.append(Vector3(v.x, face[0].y - dy, v.z))
	return out
