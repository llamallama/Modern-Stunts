class_name CarGround
extends RefCounted
## Where Chocolate Stunts puts a car's underside (hires/shape3d_car_ground.c, frame_car_render.c).
## `offset` is the lowest visible point of the car's own model (polygons with an area, lines, points,
## the bottoms of the tires, spheres) minus CAR_PHYSICS_TIRE_BOTTOM; the car is drawn moved by
## (0, -offset, 0) in its own axes so that point sits on the physics tire contact plane, 6 units below
## the body's origin, and then `surface_bias` lower again (frame_hires_car_render_offset).

const PHYSICS_TIRE_BOTTOM := -6
const NON_GRASS_HEIGHT_OFFSET := 2
const GRASS_HEIGHT_HASH_SHIFT := 8
const GRASS_HEIGHT_VARIATION_MASK := 1
const ROUNDING_ULPS := 16.0


## shape3d_hires_cache_car_ground_offset: the offset of the neutral model, before suspension moves the wheels.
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
					bottom = floorf(bottom + ROUNDING_ULPS * 2.220446049250313e-16 * (absf(center) + radius + 1.0))
				if not found or bottom < lowest:
					lowest = int(bottom)
				found = true
		elif type == StuntsShape.PRIM_SPHERE:
			var d := ceilf((pts[1] - pts[0]).length())
			if d > 0.0:
				spheres.append([floorf(pts[0].y), d])
		elif type == StuntsShape.PRIM_PARTICLE or type == StuntsShape.PRIM_LINE or _has_area(pts):
			for p in pts:
				var y := int(floorf(p.y)) if precise else int(p.y)
				if not found or y < lowest:
					lowest = y
				found = true
	for sphere in spheres:
		# draw_sphere's vertical extent at the nominal aspect (the projection is not known here)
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


## frame_hires_car_render_offset's bias: the road artwork lies 2 units below the collision surface; on grass
## the surface varies by ((x ^ z) >> 8) & 1 at each grass wheel, the lowest of those is used.
static func surface_bias(surfaces: Array[int], contacts: Array[Vector3], grass: int) -> int:
	var bias := NON_GRASS_HEIGHT_OFFSET
	for w in 4:
		if surfaces[w] == grass:
			var x := int(floorf(contacts[w].x))
			var z := int(floorf(contacts[w].z))
			var variation := (((x ^ z) & 0xFFFF) >> GRASS_HEIGHT_HASH_SHIFT) & GRASS_HEIGHT_VARIATION_MASK
			bias = mini(bias, variation)
	return bias
