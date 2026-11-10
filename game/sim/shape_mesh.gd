class_name ShapeMesh
extends RefCounted
## Builds Godot meshes from StuntsShape polygons, colored through the palette.

## Original units to Godot units; one tile is 10.24 units. The original's axes
## are left-handed (+X east, +Y up, +Z north), Godot's right-handed, so Z is negated.
const SCALE := 0.01
## set_projection(35, 33, 320, 200): the outside view has half-angles of 99 and 93
## units (1/1024 turns) and is shown at 4:3, so x is stretched against a true
## perspective by cot(99) * (4 / 3) / cot(93).
const CAMERA_FOV := 65.39
const HORIZONTAL_STRETCH := 1.2316
## preRender_wheel's constants, 14-bit fractions in the original: the ring point
## coefficients and the hub's size relative to the wheel.
const WHEEL_SIDE := 0x393E / 16384.0
const WHEEL_DIAGONAL := 0x2D41 / 16384.0
const WHEEL_HUB := 0x2500 / 16384.0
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
	POSITION.x *= %s;
}
void fragment() {
	ALBEDO = COLOR.rgb;
%s}
"""

## Lines (the original's primitive type 2) are 1/864 of the view height thick,
## measured along the line's minor axis as a line rasteriser draws them. The width
## comes from the user's real-game screenshots (2 pixels at 1728 high, on near and
## far signs alike), not from the source. Each is a quad widened in screen space;
## UV.x is the depth layer, UV.y the side, CUSTOM0 the other end of the line.
const LINE_SHADER_CODE := """
shader_type spatial;
render_mode unshaded, cull_disabled;
void vertex() {
	vec3 a = (MODELVIEW_MATRIX * vec4(VERTEX, 1.0)).xyz;
	vec3 b = (MODELVIEW_MATRIX * vec4(CUSTOM0.xyz, 1.0)).xyz;
	vec3 p = a;
	vec3 q = b;
	if (p.z > -0.1 && q.z < -0.1) p = mix(q, p, (-0.1 - q.z) / (p.z - q.z));
	if (q.z > -0.1 && p.z < -0.1) q = mix(p, q, (-0.1 - p.z) / (q.z - p.z));
	vec4 cp = PROJECTION_MATRIX * vec4(p, 1.0);
	vec4 cq = PROJECTION_MATRIX * vec4(q, 1.0);
	cp.x *= %s;
	cq.x *= %s;
	vec2 dir = normalize((cq.xy / cq.w - cp.xy / cp.w) * VIEWPORT_SIZE);
	a -= normalize(a) * UV.x * %s;
	a *= 1.0 - UV.x * %s;
	POSITION = PROJECTION_MATRIX * vec4(a, 1.0);
	POSITION.x *= %s;
	vec2 offset = abs(dir.x) >= abs(dir.y)
		? vec2(0.0, sign(dir.x) / 864.0)
		: vec2(-sign(dir.y) * (VIEWPORT_SIZE.y / VIEWPORT_SIZE.x) / 864.0, 0.0);
	POSITION.xy += offset * UV.y * POSITION.w;
}
void fragment() {
	ALBEDO = COLOR.rgb;
}
"""

var _data: StuntsData
var _cache := {}
var _line_material := ShaderMaterial.new()
var _material := ShaderMaterial.new()
var _blend_material := ShaderMaterial.new()


func _init(data: StuntsData) -> void:
	_data = data
	var opaque := Shader.new()
	opaque.code = SHADER_CODE % [str(LAYER_DEPTH_PUSH), str(LAYER_DEPTH_BIAS), str(HORIZONTAL_STRETCH), ""]
	_material.shader = opaque
	var blend := Shader.new()
	blend.code = SHADER_CODE % [str(LAYER_DEPTH_PUSH), str(LAYER_DEPTH_BIAS), str(HORIZONTAL_STRETCH), "\tALPHA = COLOR.a;\n"]
	_blend_material.shader = blend
	var line := Shader.new()
	line.code = LINE_SHADER_CODE % [str(HORIZONTAL_STRETCH), str(HORIZONTAL_STRETCH), str(LAYER_DEPTH_PUSH), str(LAYER_DEPTH_BIAS), str(HORIZONTAL_STRETCH)]
	_line_material.shader = line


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


## The distinct view sector masks of a shape's lines, one mesh per mask.
func line_masks(shape_name: String) -> Array[int]:
	var masks: Array[int] = []
	var shape: StuntsShape = _data.shapes.get(shape_name)
	if shape != null:
		for prim in shape.prims:
			if prim.type == StuntsShape.PRIM_LINE and not masks.has(prim.cull1):
				masks.append(prim.cull1)
	return masks


## The shape's lines with the given view sector mask, in the given paint.
func line_mesh(shape_name: String, paint: int, mask: int) -> ArrayMesh:
	var key := "%s/%d/lines/%d" % [shape_name, paint, mask]
	if _cache.has(key):
		return _cache[key]
	var shape: StuntsShape = _data.shapes[shape_name]
	var top_layer := 1
	for layer in Coplanar.analyze(shape).layers:
		top_layer = maxi(top_layer, layer)
	var verts := PackedVector3Array()
	var colors := PackedColorArray()
	var uvs := PackedVector2Array()
	var others := PackedFloat32Array()
	for prim in shape.prims:
		if prim.type != StuntsShape.PRIM_LINE or prim.cull1 != mask:
			continue
		var materials: PackedByteArray = prim.materials
		var color := material_color(materials[mini(paint, materials.size() - 1)])
		var a := _to_godot(shape.verts[prim.indices[0]])
		var b := _to_godot(shape.verts[prim.indices[1]])
		# two triangles; the far end's side is negated because its direction is reversed
		for corner in [[a, b, 1.0], [a, b, -1.0], [b, a, -1.0], [a, b, -1.0], [b, a, 1.0], [b, a, -1.0]]:
			verts.append(corner[0])
			colors.append(color)
			uvs.append(Vector2(top_layer + 1, corner[2]))
			others.append_array([corner[1].x, corner[1].y, corner[1].z])
	var arrays := []
	arrays.resize(Mesh.ARRAY_MAX)
	arrays[Mesh.ARRAY_VERTEX] = verts
	arrays[Mesh.ARRAY_COLOR] = colors
	arrays[Mesh.ARRAY_TEX_UV] = uvs
	arrays[Mesh.ARRAY_CUSTOM0] = others
	var mesh := ArrayMesh.new()
	mesh.add_surface_from_arrays(Mesh.PRIMITIVE_TRIANGLES, arrays, [], {}, Mesh.ARRAY_CUSTOM_RGB_FLOAT << Mesh.ARRAY_FORMAT_CUSTOM0_SHIFT)
	mesh.surface_set_material(0, _line_material)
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


## Mesh for a car body: its shape without the wheels, which move while driving.
func build(shape: StuntsShape, paint: int) -> ArrayMesh:
	return _build(shape, paint, 0, false)


## Replaces the contents of `mesh` with the shape's wheels as they are now.
func update_wheels(mesh: ArrayMesh, shape: StuntsShape, paint: int) -> void:
	var verts := PackedVector3Array()
	var colors := PackedColorArray()
	for prim in shape.prims:
		if prim.type == StuntsShape.PRIM_WHEEL:
			var materials: PackedByteArray = prim.materials
			_add_wheel(shape, prim.indices, materials[mini(paint, materials.size() - 1)], verts, colors)
	var uvs := PackedVector2Array()
	uvs.resize(verts.size())
	mesh.clear_surfaces()
	_add_surface(mesh, verts, colors, uvs, _material)


func _build(shape: StuntsShape, paint: int, base_layer: int, wheels := true) -> ArrayMesh:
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
			if not wheels:
				continue
			_add_wheel(shape, indices, mat, verts, colors)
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


## A wheel primitive holds two cap centers, each followed by two radius points.
## preRender_wheel draws the tread in the material's color, a ring in the next
## color and the hub in the one after. The original builds its 16-point rings on
## screen from the projected points of the nearer cap; here they are built on both
## caps in the shape's space, with the same coefficients, and depth picks the nearer.
func _add_wheel(shape: StuntsShape, idx: PackedByteArray, material: int, verts: PackedVector3Array, colors: PackedColorArray) -> void:
	const POINTS := 16
	var tread := material_color(material)
	var side := material_color(material + 1)
	var hub := material_color(material + 2)
	for k in 2:
		var center := shape.verts[idx[k * 3]]
		var a := shape.verts[idx[k * 3 + 1]] - center
		var b := shape.verts[idx[k * 3 + 2]] - center
		var outer := _wheel_ring(center, a, b)
		var inner := _wheel_ring(center, a * WHEEL_HUB, b * WHEEL_HUB)
		var to_far := shape.verts[idx[3]] - center
		for i in POINTS:
			var j := (i + 1) % POINTS
			_add_quad(outer[i], outer[j], inner[j], inner[i], side, verts, colors)
			_add_quad(center, inner[i], inner[j], inner[j], hub, verts, colors)
			if k == 0:
				_add_quad(outer[i], outer[j], outer[j] + to_far, outer[i] + to_far, tread, verts, colors)


## preRender_wheel_helper3: 16 points around `center`, not quite a true circle.
func _wheel_ring(center: Vector3, a: Vector3, b: Vector3) -> PackedVector3Array:
	var half := [a, (a + b * 0.5) * WHEEL_SIDE, (a + b) * WHEEL_DIAGONAL, (b + a * 0.5) * WHEEL_SIDE,
		b, (b - a * 0.5) * WHEEL_SIDE, (b - a) * WHEEL_DIAGONAL, (b * 0.5 - a) * WHEEL_SIDE]
	var ring := PackedVector3Array()
	for v in half:
		ring.append(center + v)
	for v in half:
		ring.append(center - v)
	return ring


func _add_quad(p: Vector3, q: Vector3, r: Vector3, s: Vector3, color: Color, verts: PackedVector3Array, colors: PackedColorArray) -> void:
	for v in [p, q, r, p, r, s]:
		verts.append(_to_godot(v))
		colors.append(color)
