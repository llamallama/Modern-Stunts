class_name CarGround
extends RefCounted
## Where Chocolate Stunts puts a car's underside (shape3d_car_ground.c): drawn
## moved by -offset, then surface_bias lower: its lowest point on the tires.

const PHYSICS_TIRE_BOTTOM := -6
const NON_GRASS_HEIGHT_OFFSET := 2
const GRASS_HEIGHT_HASH_SHIFT := 8
const GRASS_HEIGHT_VARIATION_MASK := 1
const ROUNDING_ULPS := 16.0
const DBL_EPSILON := 2.220446049250313e-16


## shape3d_hires_cache_car_ground_offset: the neutral model's lowest point
## (areas, lines, points, tire bottoms, spheres) minus the tire plane, y -6.
static func offset(shape: StuntsShape) -> int:
	var precise := shape.classic != null
	var lowest := 0
	var found := false
	var spheres: Array = []
	for prim in shape.prims:
		var type: int = prim.type
		if type < 1 or type > StuntsShape.PRIM_WHEEL or int(prim.cull1) == 0:
			continue
		var idx: PackedInt32Array = prim.indices
		var pts: Array[Vector3] = []
		for i in idx:
			var v := shape.verts[i]
			if not precise:
				v = Vector3(int(v.x), int(v.y), int(v.z))
			pts.append(v)
		if type == StuntsShape.PRIM_WHEEL:
			var radius := 0.0
			var has_rim := false
			for rim in [0, 3]:
				if not _has_area(pts.slice(rim, rim + 3)):
					continue
				var fy := pts[rim + 1].y - pts[rim].y
				var sy := pts[rim + 2].y - pts[rim].y
				var r := sqrt(fy * fy + sy * sy)
				if not precise:
					r = ceilf(r)
				radius = maxf(radius, r)
				has_rim = true
			if has_rim:
				var center := minf(pts[0].y, pts[3].y)
				var bottom := center - radius
				if precise:
					bottom = floorf(bottom + ROUNDING_ULPS * DBL_EPSILON * (absf(center) + radius + 1.0))
				if not found or bottom < lowest:
					lowest = int(bottom)
				found = true
		elif type == StuntsShape.PRIM_SPHERE:
			var a := Vector3(int(pts[0].x), floorf(pts[0].y), int(pts[0].z))
			var b := Vector3(int(pts[1].x), floorf(pts[1].y), int(pts[1].z))
			var d := ceilf((b - a).length())
			if d > 0.0:
				spheres.append([a.y, d])
		elif type == StuntsShape.PRIM_PARTICLE or type == StuntsShape.PRIM_LINE or _has_area(pts):
			for p in pts:
				var y := int(floorf(p.y)) if precise else int(p.y)
				if not found or y < lowest:
					lowest = y
				found = true
	for sphere in spheres:
		# draw_sphere's height at the nominal aspect (the projection is unknown here)
		var bottom: int = int(sphere[0]) - int((sphere[1] + 1.0) / 2.0)
		if not found or bottom < lowest:
			lowest = bottom
		found = true
	return lowest - PHYSICS_TIRE_BOTTOM if found else 0


## Whether the points do not all lie on one line.
static func _has_area(pts: Array) -> bool:
	for i in range(1, pts.size() - 1):
		var a: Vector3 = pts[i] - pts[0]
		for j in range(i + 1, pts.size()):
			var b: Vector3 = pts[j] - pts[0]
			if a.cross(b) != Vector3.ZERO:
				return true
	return false


## frame_hires_car_render_offset's bias: road art is 2 below the surface; grass
## varies by ((x ^ z) >> 8) & 1 per grass wheel, and the lowest is used.
static func surface_bias(surfaces: Array[int], contacts: Array[Vector3], grass: int) -> int:
	var bias := NON_GRASS_HEIGHT_OFFSET
	for w in 4:
		if surfaces[w] == grass:
			var x := int(floorf(contacts[w].x))
			var z := int(floorf(contacts[w].z))
			var variation := (((x ^ z) & 0xFFFF) >> GRASS_HEIGHT_HASH_SHIFT) & GRASS_HEIGHT_VARIATION_MASK
			bias = mini(bias, variation)
	return bias
