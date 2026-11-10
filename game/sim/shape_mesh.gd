class_name ShapeMesh
extends RefCounted
## Builds Godot meshes from StuntsShape polygons, colored through the palette.

## Original units to Godot units; one tile is 10.24 units. The original's axes
## are left-handed (+X east, +Y up, +Z north), Godot's right-handed, so Z is negated.
const SCALE := 0.01
## Coplanar overlapping polygons (road markings, windows, kerbs) are drawn in
## list order by the original, with z-bias flagged ones last. A depth buffer
## would flicker, so each layer is pulled towards the camera along its view ray
## by this fraction of its distance in the vertex shader: the geometry and its
## screen position do not change, only the depth value does.
const LAYER_DEPTH_BIAS := 0.00015
## The original's integer vertices leave markings up to a couple of units off
## the surface they lie on (more on slopes), so each layer also gets a fixed
## push towards the camera, in world units.
const LAYER_DEPTH_PUSH := 0.03
## Markings are snapped onto their surface and then lifted this much, in shape units.
const MARKING_LIFT := 0.5
## Only a surface this close to a marking can be the one it lies on. Across every
## shape in the game real markings are at most 10.8 units off their surface; the
## next distance is 40, polygons that merely carry the z-bias flag.
const MARKING_SNAP_RANGE := 12.0

## Terrain shapes sit under roads and buildings that share their plane (a road on
## a hilltop lies exactly on the hill block), so they are pushed back one layer.
const BACK_SHAPES := ["high", "lake", "lakc", "goup", "gouo", "goui"]

const SHADER_CODE := """
shader_type spatial;
render_mode unshaded, cull_disabled;
void vertex() {
	vec3 v = (MODELVIEW_MATRIX * vec4(VERTEX, 1.0)).xyz;
	v -= normalize(v) * UV.x * %s;
	v *= 1.0 - UV.x * %s;
	POSITION = PROJECTION_MATRIX * vec4(v, 1.0);
}
void fragment() {
	ALBEDO = COLOR.rgb;
%s}
"""

var _data: StuntsData
var _cache := {}
var _material := ShaderMaterial.new()
var _blend_material := ShaderMaterial.new()


func _init(data: StuntsData) -> void:
	_data = data
	var opaque := Shader.new()
	opaque.code = SHADER_CODE % [str(LAYER_DEPTH_PUSH), str(LAYER_DEPTH_BIAS), ""]
	_material.shader = opaque
	var blend := Shader.new()
	blend.code = SHADER_CODE % [str(LAYER_DEPTH_PUSH), str(LAYER_DEPTH_BIAS), "\tALPHA = COLOR.a;\n"]
	_blend_material.shader = blend


## Mesh for a shape with the given paint job index, or null if it has no polygons.
func get_mesh(shape_name: String, paint: int) -> ArrayMesh:
	var key := "%s/%d" % [shape_name, paint]
	if _cache.has(key):
		return _cache[key]
	var shape: StuntsShape = _data.shapes.get(shape_name)
	var mesh: ArrayMesh = null
	if shape != null:
		mesh = _build(shape, paint, -1 if shape_name in BACK_SHAPES else 0)
	_cache[key] = mesh
	return mesh


## A road marking (z-bias polygon) lies on a surface in the original but its
## integer vertices can sit a couple of units below it, worst on slopes. This
## puts each vertex on the plane of the nearest flat-ish polygon above or below
## it, a hair above; with no surface in range the polygon stays where it is.
func _snap_marking(shape: StuntsShape, marking: PackedVector3Array) -> PackedVector3Array:
	if marking.size() < 3 or absf(_poly_normal(marking).y) < 0.5:
		return marking
	var center := Vector3.ZERO
	for v in marking:
		center += v
	center /= marking.size()
	var best_dist := MARKING_SNAP_RANGE
	var best_y := -INF
	var best_normal := Vector3.ZERO
	var best_point := Vector3.ZERO
	for prim in shape.prims:
		if prim.type < 3 or prim.type > 10 or prim.flags & StuntsShape.PRIM_FLAG_ZBIAS:
			continue
		var base := PackedVector3Array()
		for idx in prim.indices:
			base.append(shape.verts[idx])
		var n := _poly_normal(base)
		if absf(n.y) < 0.5 or not _inside_xz(base, Vector2(center.x, center.z)):
			continue
		var y := base[0].y - (n.x * (center.x - base[0].x) + n.z * (center.z - base[0].z)) / n.y
		if absf(y - center.y) <= best_dist:
			best_dist = absf(y - center.y)
			best_y = y
			best_normal = n
			best_point = base[0]
	if best_y == -INF:
		return marking
	var out := PackedVector3Array()
	for v in marking:
		var y := best_point.y - (best_normal.x * (v.x - best_point.x) + best_normal.z * (v.z - best_point.z)) / best_normal.y
		out.append(Vector3(v.x, y + MARKING_LIFT, v.z))
	return out


static func _to_godot(v: Vector3) -> Vector3:
	return Vector3(v.x, v.y, -v.z) * SCALE


func _poly_normal(poly: PackedVector3Array) -> Vector3:
	var n := Vector3.ZERO
	for i in poly.size():
		var a := poly[i]
		var b := poly[(i + 1) % poly.size()]
		n.x += (a.y - b.y) * (a.z + b.z)
		n.y += (a.z - b.z) * (a.x + b.x)
		n.z += (a.x - b.x) * (a.y + b.y)
	return n.normalized() if n.length() > 1e-6 else Vector3.ZERO


## Point in a convex polygon seen from above, with a little slack.
func _inside_xz(poly: PackedVector3Array, p: Vector2) -> bool:
	var sign := 0.0
	for i in poly.size():
		var a := Vector2(poly[i].x, poly[i].z)
		var b := Vector2(poly[(i + 1) % poly.size()].x, poly[(i + 1) % poly.size()].z)
		var cross := (b - a).cross(p - a)
		if absf(cross) < 1.0:
			continue
		if sign == 0.0:
			sign = signf(cross)
		elif signf(cross) != sign:
			return false
	return true


## Palette color of a shape material; materials map through the game's color list.
func material_color(material: int) -> Color:
	var index: int = MaterialColors.PALETTE_INDEX[material] if material < MaterialColors.PALETTE_INDEX.size() else material
	return _data.palette[index & 0xFF]


## Mesh for a shape that is not in the shared shape table (such as a car).
func build(shape: StuntsShape, paint: int) -> ArrayMesh:
	return _build(shape, paint, 0)


func _build(shape: StuntsShape, paint: int, base_layer: int) -> ArrayMesh:
	var verts := PackedVector3Array()
	var colors := PackedColorArray()
	var uvs := PackedVector2Array()
	var blend_verts := PackedVector3Array()
	var blend_colors := PackedColorArray()
	var blend_uvs := PackedVector2Array()
	var layers: PackedInt32Array = Coplanar.analyze(shape).layers
	for prim_index in shape.prims.size():
		var prim: Dictionary = shape.prims[prim_index]
		var indices: PackedByteArray = prim.indices
		var materials: PackedByteArray = prim.materials
		var mat := materials[mini(paint, materials.size() - 1)] if materials.size() > 0 else 0
		var color := material_color(mat)
		# Dithered materials only fill part of their pixels in the original, so the
		# background shows through; they are drawn blended by their fill fraction.
		var blended := false
		if mat < MaterialColors.PATTERN.size() and MaterialColors.PATTERN[mat] == 1:
			color.a = _fill_fraction(MaterialColors.PATTERN_MASK[mat])
			if color.a <= 0.0:
				continue
			blended = true
		if prim.type == StuntsShape.PRIM_WHEEL:
			_add_wheel(shape, indices, color, verts, colors)
			while uvs.size() < verts.size():
				uvs.append(Vector2.ZERO)
			continue
		if prim.type < 3 or prim.type > 10:
			continue
		# z-biased polygons (road markings) always sit on top of their surface
		var layer := Vector2(base_layer + maxi(layers[prim_index], 1 if prim.flags & StuntsShape.PRIM_FLAG_ZBIAS else 0), 0.0)
		var poly := PackedVector3Array()
		for idx in indices:
			poly.append(shape.verts[idx])
		if prim.flags & StuntsShape.PRIM_FLAG_ZBIAS:
			poly = _snap_marking(shape, poly)
		for k in range(1, poly.size() - 1):
			for v in [poly[0], poly[k], poly[k + 1]]:
				if blended:
					blend_verts.append(_to_godot(v))
					blend_colors.append(color)
					blend_uvs.append(layer)
				else:
					verts.append(_to_godot(v))
					colors.append(color)
					uvs.append(layer)
	if verts.is_empty() and blend_verts.is_empty():
		return null
	var mesh := ArrayMesh.new()
	_add_surface(mesh, verts, colors, uvs, _material)
	_add_surface(mesh, blend_verts, blend_colors, blend_uvs, _blend_material)
	return mesh


func _add_surface(mesh: ArrayMesh, verts: PackedVector3Array, colors: PackedColorArray, uvs: PackedVector2Array, material: ShaderMaterial) -> void:
	if verts.is_empty():
		return
	var arrays := []
	arrays.resize(Mesh.ARRAY_MAX)
	arrays[Mesh.ARRAY_VERTEX] = verts
	arrays[Mesh.ARRAY_COLOR] = colors
	arrays[Mesh.ARRAY_TEX_UV] = uvs
	mesh.add_surface_from_arrays(Mesh.PRIMITIVE_TRIANGLES, arrays)
	mesh.surface_set_material(mesh.get_surface_count() - 1, material)


## Fraction of the pixels a 4x4 dither mask paints.
func _fill_fraction(mask: int) -> float:
	var bits := 0
	for i in 16:
		bits += (mask >> i) & 1
	return bits / 16.0


## A wheel primitive holds two cap centers, each followed by an up and a forward
## radius point; it is drawn as a short prism.
func _add_wheel(shape: StuntsShape, idx: PackedByteArray, color: Color, verts: PackedVector3Array, colors: PackedColorArray) -> void:
	const SEGMENTS := 12
	var caps: Array[Vector3] = []
	var ups: Array[Vector3] = []
	var fwds: Array[Vector3] = []
	for k in 2:
		var center := shape.verts[idx[k * 3]]
		caps.append(center)
		ups.append(shape.verts[idx[k * 3 + 1]] - center)
		fwds.append(shape.verts[idx[k * 3 + 2]] - center)
	var rings: Array[PackedVector3Array] = []
	for k in 2:
		var ring := PackedVector3Array()
		for i in SEGMENTS:
			var a := TAU * i / SEGMENTS
			ring.append(_to_godot(caps[k] + ups[k] * cos(a) + fwds[k] * sin(a)))
		rings.append(ring)
	for i in SEGMENTS:
		var j := (i + 1) % SEGMENTS
		for tri in [[rings[0][i], rings[1][i], rings[1][j]], [rings[0][i], rings[1][j], rings[0][j]]]:
			verts.append_array(tri)
			for _n in 3:
				colors.append(color)
		for k in 2:
			verts.append(_to_godot(caps[k]))
			verts.append(rings[k][i])
			verts.append(rings[k][j])
			for _n in 3:
				colors.append(color)
