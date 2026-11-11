class_name ShapeOrder
extends RefCounted
## Which primitives of a shape the original draws from a given view, and in which
## order: a port of the primitive loop of transformed_shape_op (shape3d.c) and of
## insert_newest_poly_in_poly_linked_list_40ED6 (asmorig/seg006.asm).
##
## Every primitive that passes the culling gets a depth key (the average view
## depth of its vertices; a wheel's nearer cap centre; a line's two ends) and the
## list is kept in descending key order: far first, equal keys in file order.
## A primitive flagged z-bias (flag 2) is inserted right after the one inserted
## before it, whatever its key. The original paints in that order with no depth
## test inside a shape.

## Vertices nearer than this (view depth) are clipped away.
const NEAR := 12.0


## view: every vertex in the original's view space (x right, y up, z forward, shape
## units). mask1 and mask2: the view sector bits (var_45C, var_A: all ones and zero
## when the shape is too close for the sector test). sorted: false makes every
## primitive follow the previous one (ts_flags & 1). Returns [{prim, near_first}] in
## drawing order; near_first tells which cap of a wheel is the nearer one.
static func plan(shape: StuntsShape, view: PackedVector3Array, mask1: int, mask2: int, sorted := true) -> Array[Dictionary]:
	var keys: Array[int] = []
	var list: Array[Dictionary] = []
	var skip_overlays := false
	var last := -1  # poly_linklist_40ED6_iter4: the entry inserted last
	for i in shape.prims.size():
		var prim: Dictionary = shape.prims[i]
		var flags: int = prim.flags
		var overlay := (flags & StuntsShape.PRIM_FLAG_ZBIAS) != 0
		# a primitive that was not drawn takes the z-bias primitives that follow it along
		if overlay and skip_overlays:
			continue
		var drawn := _consider(shape, prim, i, view, mask1, mask2)
		if drawn.is_empty():
			if not overlay:
				skip_overlays = true
			continue
		skip_overlays = false
		var key: int = drawn.key
		drawn["prim"] = i
		var at := list.size()
		if sorted and not overlay:
			at = 0
			while at < list.size() and keys[at] >= key:
				at += 1
		else:
			at = last + 1
		last = at
		list.insert(at, drawn)
		keys.insert(at, key)
	return list


## Drawn or not: {key, near_first} when drawn, empty when culled.
static func _consider(shape: StuntsShape, prim: Dictionary, index: int, view: PackedVector3Array, mask1: int, mask2: int) -> Dictionary:
	if (prim.cull1 & mask1) == 0:
		return {}
	var type: int = prim.type
	var idx: PackedByteArray = prim.indices
	var count := idx.size()
	if count == 0 or type == StuntsShape.PRIM_PARTICLE:
		return {}
	var behind := 0
	for n in count:
		if view[idx[n]].z < NEAR:
			behind += 1
	if behind == count:
		return {}
	if type == StuntsShape.PRIM_LINE:
		return {"key": (_z(view[idx[0]]) + _z(view[idx[1]])) >> 1, "near_first": true}
	if type == StuntsShape.PRIM_SPHERE:
		if behind != 0:
			return {}
		return {"key": (_z(view[idx[0]]) + _z(view[idx[1]])) >> 1, "near_first": true}
	if type == StuntsShape.PRIM_WHEEL:
		if behind != 0:
			return {}
		var first := _facing([_screen(view[idx[0]]), _screen(view[idx[1]]), _screen(view[idx[2]])])
		return {"key": _z(view[idx[0 if first else 3]]), "near_first": first}
	var sum := 0
	for n in count:
		sum += _z(view[idx[n]])
	# clip the polygon at the near plane (vector_op_unk with z = 0xC)
	var clipped := PackedVector3Array()
	for n in count:
		var a := view[idx[n]]
		var b := view[idx[(n + 1) % count]]
		if a.z >= NEAR:
			clipped.append(a)
		if (a.z >= NEAR) != (b.z >= NEAR):
			clipped.append(a.lerp(b, (NEAR - a.z) / (b.z - a.z)))
	if clipped.size() == 0:
		return {}
	var shown: bool = (prim.flags & StuntsShape.PRIM_FLAG_TWOSIDED) != 0 or (mask2 & prim.cull2) != 0
	if not shown and clipped.size() >= 3:
		shown = _facing([_screen(clipped[0]), _screen(clipped[1]), _screen(clipped[2])])
	if not shown:
		return {}
	return {"key": _average(sum, count), "near_first": true}


## Depth as the original holds it: a whole number.
static func _z(v: Vector3) -> int:
	return floori(v.z)


## The shifts and the division of transformed_shape_op: floor for a power of two, truncation otherwise.
static func _average(sum: int, count: int) -> int:
	match count:
		1:
			return sum
		2:
			return sum >> 1
		4:
			return sum >> 2
		8:
			return sum >> 3
	return int(sum / float(count)) if sum >= 0 else -int(-sum / count)


## Screen position in 320x200 pixels with y down, from the projection of the outside view (65.39 degrees across 320 pixels).
static func _screen(v: Vector3) -> Vector2:
	return Vector2(roundf(v.x / v.z * 249.0), roundf(-v.y / v.z * 207.5))


## is_facing_camera: the first three points of the polygon on screen.
static func _facing(pts: Array) -> bool:
	var dx0: float = pts[0].x - pts[1].x
	var dx1: float = pts[2].x - pts[1].x
	if dx0 == 0.0 and dx1 == 0.0:
		return false
	var dy0: float = pts[0].y - pts[1].y
	var dy1: float = pts[2].y - pts[1].y
	if dy0 == 0.0 and dy1 == 0.0:
		return false
	return dx1 * dy0 - dx0 * dy1 > 0.0
