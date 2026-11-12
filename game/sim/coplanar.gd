class_name Coplanar
extends RefCounted
## Finds polygons of a shape that lie in the same plane and overlap, which the
## original draws in list order (and with a z-bias flag) but a depth buffer
## cannot tell apart. Each primitive gets a layer: 0 for the lowest, higher for
## polygons that must be drawn on top of an overlapping coplanar one.

const PLANE_EPS := 2.0  # distance tolerance in shape units (integer vertices)
const NORMAL_EPS := 0.03  # 1 - |dot| of the normals: about 14 degrees
const OVERLAP_EPS := 0.5  # shared extent needed on every axis to count as overlap


## Returns {layers: PackedInt32Array per primitive, normals: Array[Vector3] per
## primitive, pairs: number of overlapping coplanar pairs}.
static func analyze(shape: StuntsShape, normal_eps := NORMAL_EPS, plane_eps := PLANE_EPS) -> Dictionary:
	var count := shape.prims.size()
	var normals: Array[Vector3] = []
	var offsets := PackedFloat32Array()
	var polys: Array[PackedVector3Array] = []
	for prim in shape.prims:
		var poly := PackedVector3Array()
		if prim.type >= 3 and prim.type <= 10:
			for idx in prim.indices:
				poly.append(shape.verts[idx])
		polys.append(poly)
		var n := _normal(poly)
		normals.append(n)
		offsets.append(n.dot(poly[0]) if poly.size() > 0 else 0.0)

	# Draw order: z-biased polygons after plain ones, then list order.
	var order: Array[int] = []
	for i in count:
		order.append(i)
	order.sort_custom(func(a: int, b: int) -> bool:
		var fa: int = shape.prims[a].flags & StuntsShape.PRIM_FLAG_ZBIAS
		var fb: int = shape.prims[b].flags & StuntsShape.PRIM_FLAG_ZBIAS
		if fa != fb:
			return fa < fb
		return a < b)

	var layers := PackedInt32Array()
	layers.resize(count)
	var pairs := 0
	for oi in order.size():
		var j := order[oi]
		if normals[j] == Vector3.ZERO:
			continue
		for oj in oi:
			var i := order[oj]
			if normals[i] == Vector3.ZERO:
				continue
			var dot := normals[i].dot(normals[j])
			if absf(absf(dot) - 1.0) > normal_eps:
				continue
			if absf(offsets[i] - signf(dot) * offsets[j]) > plane_eps:
				continue
			if _overlap(polys[i], polys[j], normals[j]):
				pairs += 1
				layers[j] = maxi(layers[j], layers[i] + 1)
	return {"layers": layers, "normals": normals, "pairs": pairs}


static func _normal(poly: PackedVector3Array) -> Vector3:
	if poly.size() < 3:
		return Vector3.ZERO
	# Newell's method, robust for any simple polygon.
	var n := Vector3.ZERO
	for i in poly.size():
		var a := poly[i]
		var b := poly[(i + 1) % poly.size()]
		n.x += (a.y - b.y) * (a.z + b.z)
		n.y += (a.z - b.z) * (a.x + b.x)
		n.z += (a.x - b.x) * (a.y + b.y)
	return n.normalized() if n.length() > 1e-6 else Vector3.ZERO


## Overlap test for two coplanar convex polygons: project along the dominant
## normal axis and look for a separating axis.
static func _overlap(a: PackedVector3Array, b: PackedVector3Array, normal: Vector3) -> bool:
	var drop := 0
	if absf(normal.y) >= absf(normal.x) and absf(normal.y) >= absf(normal.z):
		drop = 1
	elif absf(normal.z) >= absf(normal.x):
		drop = 2
	var pa := _project(a, drop)
	var pb := _project(b, drop)
	for poly in [pa, pb]:
		for i in poly.size():
			var edge: Vector2 = poly[(i + 1) % poly.size()] - poly[i]
			if edge.length() < 1e-6:
				continue
			var axis := Vector2(-edge.y, edge.x).normalized()
			var ra := _range(pa, axis)
			var rb := _range(pb, axis)
			if minf(ra.y, rb.y) - maxf(ra.x, rb.x) < OVERLAP_EPS:
				return false
	return true


static func _project(poly: PackedVector3Array, drop: int) -> PackedVector2Array:
	var out := PackedVector2Array()
	for v in poly:
		match drop:
			0:
				out.append(Vector2(v.y, v.z))
			1:
				out.append(Vector2(v.x, v.z))
			_:
				out.append(Vector2(v.x, v.y))
	return out


static func _range(poly: PackedVector2Array, axis: Vector2) -> Vector2:
	var lo := INF
	var hi := -INF
	for p in poly:
		var d := p.dot(axis)
		lo = minf(lo, d)
		hi = maxf(hi, d)
	return Vector2(lo, hi)
