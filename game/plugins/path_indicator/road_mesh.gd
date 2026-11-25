extends RefCounted
## The road surface of one of the original's drawings as a tint mesh: the
## polygons of the surface's colour, culled and layered as TrackMesh does,
## half a layer above the surface so markings stay on top.


## The palette index of `shape`'s road at `paint`: the colour of its largest
## polygon that faces up, -1 for none.
static func road_colour(shape: StuntsShape, paint: int) -> int:
	var best := -1
	var area := 0.0
	for prim: Dictionary in shape.prims:
		if not _is_surface(prim):
			continue
		var poly := _corners(shape, prim)
		var size := _area(poly)
		if absf(_front(poly).y) > 0.7 and size > area:
			area = size
			best = _palette(prim, paint)
	return best


## Null when no polygon has the road's colour.
static func build(shape: StuntsShape, paint: int) -> ArrayMesh:
	var road := road_colour(shape, paint)
	if road < 0:
		return null
	var layers := Coplanar.analyze(shape)
	var verts := PackedVector3Array()
	var uvs := PackedVector2Array()
	var sides := PackedFloat32Array()
	for i in shape.prims.size():
		var prim: Dictionary = shape.prims[i]
		if not _is_surface(prim) or _palette(prim, paint) != road:
			continue
		var poly := _corners(shape, prim)
		var n := _front(poly)
		if n == Vector3.ZERO:
			continue
		var two_sided := 1.0 if prim.flags & StuntsShape.PRIM_FLAG_TWOSIDED else 0.0
		for k in _triangulate(poly):
			verts.append(Vector3(poly[k].x, poly[k].y, -poly[k].z) * ShapeMesh.SCALE)
			uvs.append(Vector2(layers[i] + 0.5, two_sided))
			sides.append_array([n.x, n.y, n.z, n.dot(Vector3(poly[0].x, poly[0].y, -poly[0].z)) * ShapeMesh.SCALE])
	if verts.is_empty():
		return null
	var arrays := []
	arrays.resize(Mesh.ARRAY_MAX)
	arrays[Mesh.ARRAY_VERTEX] = verts
	arrays[Mesh.ARRAY_TEX_UV] = uvs
	arrays[Mesh.ARRAY_CUSTOM0] = sides
	var mesh := ArrayMesh.new()
	mesh.add_surface_from_arrays(Mesh.PRIMITIVE_TRIANGLES, arrays, [], {}, Mesh.ARRAY_CUSTOM_RGBA_FLOAT << Mesh.ARRAY_FORMAT_CUSTOM0_SHIFT)
	return mesh


## A polygon without the z-bias flag, which marks the road markings.
static func _is_surface(prim: Dictionary) -> bool:
	if not StuntsShape.is_polygon(prim.type) or prim.flags & StuntsShape.PRIM_FLAG_ZBIAS:
		return false
	var materials: PackedByteArray = prim.materials
	return materials.size() > 0


## The side TrackMesh shows (Godot's axes), normalised; zero without an area.
static func _front(poly: PackedVector3Array) -> Vector3:
	var g: Array[Vector3] = []
	for p in poly.slice(0, 3):
		g.append(Vector3(p.x, p.y, -p.z))
	return (-(g[1] - g[0]).cross(g[2] - g[0])).normalized()


## -1 for a dithered material, which the tint skips.
static func _palette(prim: Dictionary, paint: int) -> int:
	var materials: PackedByteArray = prim.materials
	var mat: int = (materials[mini(paint, materials.size() - 1)] if materials.size() > 0 else 0)
	if mat == 0x2D:
		mat = 0x2E
	if mat < MaterialColors.PATTERN.size() and MaterialColors.PATTERN[mat] == 1:
		return -1
	return MaterialColors.PALETTE_INDEX[mat] if mat < MaterialColors.PALETTE_INDEX.size() else mat


## In the shape's own axes (not yet converted for Godot).
static func _corners(shape: StuntsShape, prim: Dictionary) -> PackedVector3Array:
	var poly := PackedVector3Array()
	for idx in prim.indices:
		poly.append(shape.verts[idx])
	return poly


static func _area(poly: PackedVector3Array) -> float:
	var sum := Vector3.ZERO
	for i in poly.size():
		sum += poly[i].cross(poly[(i + 1) % poly.size()])
	return sum.length() / 2.0


## A fan for up to four corners, else ear clipping on the dominant axis.
static func _triangulate(poly: PackedVector3Array) -> PackedInt32Array:
	var fan := PackedInt32Array()
	for k in range(1, poly.size() - 1):
		fan.append_array([0, k, k + 1])
	if poly.size() <= 4:
		return fan
	var n := Coplanar.poly_normal(poly).abs()
	var pts := PackedVector2Array()
	for p in poly:
		if n.y >= n.x and n.y >= n.z:
			pts.append(Vector2(p.x, p.z))
		elif n.x >= n.z:
			pts.append(Vector2(p.y, p.z))
		else:
			pts.append(Vector2(p.x, p.y))
	var tris := Geometry2D.triangulate_polygon(pts)
	return tris if not tris.is_empty() else fan
