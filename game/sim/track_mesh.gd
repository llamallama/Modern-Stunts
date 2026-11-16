class_name TrackMesh
extends RefCounted
## Meshes for the track's shapes (roads, scenery, signs; everything that is not a car), restored from
## ShapeMesh as it was in commit c5be5e4, the last version whose track shapes the user judged right.
## Cars use ShapeMesh (Chocolate Stunts' rules); the two never share a build or a shader, so a change
## for one cannot move the other. See PROGRESS.md 2026-11-12 "Track and car renderers split".
##
## DEVIATIONS from a pure port of the original, all inherited from c5be5e4 and open: the layer bias and
## push constants, the marking lift and snap range; the dither hatch follows Chocolate Stunts, not
## the original's 320x200 pixel pattern. The original draws a z-bias polygon right after its parent and the polygons in sorted order;
## this draws with the GPU depth test and per-layer depth pulls instead.

## Coplanar overlapping polygons (road markings, windows, kerbs) are drawn in list order by the original,
## with z-bias flagged ones last. A depth buffer would flicker, so each layer is pulled towards the camera
## along its view ray by this fraction of its distance in the vertex shader: the geometry and its screen
## position do not change, only the depth value does.
const LAYER_DEPTH_BIAS := 0.00015
## The original's integer vertices leave markings up to a couple of units off the surface they lie on
## (more on slopes), so each layer also gets a fixed push towards the camera, in world units.
const LAYER_DEPTH_PUSH := 0.03
## Markings are snapped onto their surface and then lifted this much, in shape units.
const MARKING_LIFT := 0.5
## Only a surface this close to a marking can be the one it lies on. Across every shape in the game real
## markings are at most 10.8 units off their surface; the next distance is 40, polygons that merely carry
## the z-bias flag.
const MARKING_SNAP_RANGE := 12.0
## Coplanar's tolerances as they were in c5be5e4 (the car path uses tighter ones).
const COPLANAR_NORMAL_EPS := 0.0005
const COPLANAR_PLANE_EPS := 1.5
## Terrain shapes sit under roads and buildings that share their plane (a road on a hilltop lies exactly on
## the hill block; the track preview uses hig1-hig3 for multi-tile elements), so they are pushed back one layer.
const BACK_SHAPES := ["high", "hig1", "hig2", "hig3", "lake", "lakc", "goup", "gouo", "goui"]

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

## Lines (the original's primitive type 2) are 1/864 of the view height thick, measured along the line's
## minor axis as a line rasteriser draws them. The width comes from the user's real-game screenshots
## (2 pixels at 1728 high, on near and far signs alike), not from the source. Each is a quad widened in
## screen space; UV.x is the depth layer, UV.y the side, CUSTOM0 the other end of the line.
const LINE_SHADER_CODE := """
shader_type spatial;
render_mode unshaded, cull_disabled;
uniform vec2 line_div = vec2(864.0, 864.0);
uniform vec2 push = vec2(LINE_PUSH, LINE_BIAS);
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
	vec3 d = a;
	d -= normalize(d) * (UV.x * push.x);
	d *= 1.0 - UV.x * push.y;
	a -= normalize(a) * UV.x * push.x;
	a *= 1.0 - UV.x * push.y;
	POSITION = PROJECTION_MATRIX * vec4(a, 1.0);
	POSITION.x *= %s;
	vec4 pd = PROJECTION_MATRIX * vec4(d, 1.0);
	POSITION.z = pd.z / pd.w * POSITION.w;
	vec2 offset = abs(dir.x) >= abs(dir.y)
		? vec2(0.0, sign(dir.x) / line_div.y)
		: vec2(-sign(dir.y) * (VIEWPORT_SIZE.y / VIEWPORT_SIZE.x) / line_div.x, 0.0);
	POSITION.xy += offset * UV.y * POSITION.w;
}
void fragment() {
	ALBEDO = COLOR.rgb;
}
"""

## Dithered materials (the original paints a 4x4 pixel mask) are drawn as Chocolate Stunts' full resolution
## pixel hatch, the same way as on cars (`ShapeMesh.HATCH_CODE`); the user chose this over blending by fill
## fraction on 2026-11-12. COLOR.a carries the material index, the masks are a uniform table.
const HATCH_SHADER_CODE := """
shader_type spatial;
render_mode unshaded, cull_disabled;
uniform int hatch_masks[129];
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

var _data: StuntsData
var _cache := {}
var _line_material := ShaderMaterial.new()
var _material := ShaderMaterial.new()
var _hatch_material := ShaderMaterial.new()


func _init(data: StuntsData) -> void:
	_data = data
	var stretch: String = ShapeMesh.H_STRETCH
	var opaque := Shader.new()
	opaque.code = SHADER_CODE % [str(LAYER_DEPTH_PUSH), str(LAYER_DEPTH_BIAS), stretch, ""]
	_material.shader = opaque
	var hatch := Shader.new()
	hatch.code = HATCH_SHADER_CODE % [str(LAYER_DEPTH_PUSH), str(LAYER_DEPTH_BIAS), stretch, ShapeMesh.HATCH_CODE]
	_hatch_material.shader = hatch
	_hatch_material.set_shader_parameter("hatch_masks", PackedInt32Array(MaterialColors.PATTERN_MASK))
	var line := Shader.new()
	line.code = LINE_SHADER_CODE.replace("LINE_PUSH", str(LAYER_DEPTH_PUSH)).replace("LINE_BIAS", str(LAYER_DEPTH_BIAS)) % [stretch, stretch, stretch]
	_line_material.shader = line


## How thick lines are: 1 / div of the view's height (x for lines nearer upright, y for the rest);
## 864 each in the race.
func set_line_div(div: Vector2) -> void:
	_line_material.set_shader_parameter("line_div", div)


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
	var mesh := _build_lines(_data.shapes[shape_name], paint, mask)
	_cache[key] = mesh
	return mesh


func _analyze(shape: StuntsShape) -> PackedInt32Array:
	return Coplanar.analyze(shape, COPLANAR_NORMAL_EPS, COPLANAR_PLANE_EPS).layers


func _build_lines(shape: StuntsShape, paint: int, mask: int) -> ArrayMesh:
	var top_layer := 1
	for layer in _analyze(shape):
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
	if verts.is_empty():
		return null
	var arrays := []
	arrays.resize(Mesh.ARRAY_MAX)
	arrays[Mesh.ARRAY_VERTEX] = verts
	arrays[Mesh.ARRAY_COLOR] = colors
	arrays[Mesh.ARRAY_TEX_UV] = uvs
	arrays[Mesh.ARRAY_CUSTOM0] = others
	var mesh := ArrayMesh.new()
	mesh.add_surface_from_arrays(Mesh.PRIMITIVE_TRIANGLES, arrays, [], {}, Mesh.ARRAY_CUSTOM_RGB_FLOAT << Mesh.ARRAY_FORMAT_CUSTOM0_SHIFT)
	mesh.surface_set_material(0, _line_material)
	return mesh


## A road marking (z-bias polygon) lies on a surface in the original but its integer vertices can sit a
## couple of units below it, worst on slopes. This puts each vertex on the plane of the nearest flat-ish
## polygon above or below it, a hair above; with no surface in range the polygon stays where it is.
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
	return Vector3(v.x, v.y, -v.z) * ShapeMesh.SCALE


static func _poly_normal(poly: PackedVector3Array) -> Vector3:
	var n := Vector3.ZERO
	for i in poly.size():
		var a := poly[i]
		var b := poly[(i + 1) % poly.size()]
		n.x += (a.y - b.y) * (a.z + b.z)
		n.y += (a.z - b.z) * (a.x + b.x)
		n.z += (a.x - b.x) * (a.y + b.y)
	return n.normalized() if n.length() > 1e-6 else Vector3.ZERO


## Triangles covering the polygon's outline, as corner indices. The original fills the whole outline
## scanline by scanline (Chocolate's renderer likewise, with several active edges), so a concave outline
## (sofl's and sofr's asphalt where the curve leaves the straight) must not be fanned from its first corner,
## which fills the notch. Convex outlines keep the fan; concave ones are ear-clipped in their plane.
static func _triangulate(poly: PackedVector3Array) -> PackedInt32Array:
	var tris := PackedInt32Array()
	var n := _poly_normal(poly)
	var u := (Vector3.UP if absf(n.y) < 0.9 else Vector3.RIGHT).cross(n).normalized()
	var w := n.cross(u)
	var pts := PackedVector2Array()
	for p in poly:
		pts.append(Vector2(p.dot(u), p.dot(w)))
	var convex := true
	for i in pts.size():
		var a := pts[i]
		var b := pts[(i + 1) % pts.size()]
		var c := pts[(i + 2) % pts.size()]
		if (b - a).cross(c - b) < -1e-3:
			convex = false
	if convex or n == Vector3.ZERO:
		for k in range(1, poly.size() - 1):
			tris.append_array([0, k, k + 1])
		return tris
	var left := range(pts.size())
	while left.size() > 3:
		var clipped := false
		for i in left.size():
			var ia: int = left[(i + left.size() - 1) % left.size()]
			var ib: int = left[i]
			var ic: int = left[(i + 1) % left.size()]
			var a := pts[ia]
			var b := pts[ib]
			var c := pts[ic]
			if (b - a).cross(c - b) <= 1e-3:
				continue
			var ear := true
			for j in left:
				if j != ia and j != ib and j != ic and Geometry2D.point_is_inside_triangle(pts[j], a, b, c):
					ear = false
					break
			if ear:
				tris.append_array([ia, ib, ic])
				left.remove_at(i)
				clipped = true
				break
		if not clipped:
			break
	for k in range(1, left.size() - 1):
		tris.append_array([left[0], left[k], left[k + 1]])
	return tris


## Point in a convex polygon seen from above, with a little slack.
static func _inside_xz(poly: PackedVector3Array, p: Vector2) -> bool:
	var side := 0.0
	for i in poly.size():
		var a := Vector2(poly[i].x, poly[i].z)
		var b := Vector2(poly[(i + 1) % poly.size()].x, poly[(i + 1) % poly.size()].z)
		var cross := (b - a).cross(p - a)
		if absf(cross) < 1.0:
			continue
		if side == 0.0:
			side = signf(cross)
		elif signf(cross) != side:
			return false
	return true


## Palette color of a shape material; materials map through the game's color list.
func material_color(material: int) -> Color:
	var index: int = MaterialColors.PALETTE_INDEX[material] if material < MaterialColors.PALETTE_INDEX.size() else material
	return _data.palette[index & 0xFF]


func _build(shape: StuntsShape, paint: int, base_layer: int) -> ArrayMesh:
	var verts := PackedVector3Array()
	var colors := PackedColorArray()
	var uvs := PackedVector2Array()
	var hatch_verts := PackedVector3Array()
	var hatch_colors := PackedColorArray()
	var hatch_uvs := PackedVector2Array()
	var layers: PackedInt32Array = _analyze(shape)
	for prim_index in shape.prims.size():
		var prim: Dictionary = shape.prims[prim_index]
		var indices: PackedInt32Array = prim.indices
		var materials: PackedByteArray = prim.materials
		var mat := materials[mini(paint, materials.size() - 1)] if materials.size() > 0 else 0
		if mat == 0x2D:
			mat = 0x2E
		var color := material_color(mat)
		# Dithered materials only fill part of their pixels in the original, so the background shows through;
		# the hatch shader leaves the unpainted pixels out.
		var dithered := false
		if mat < MaterialColors.PATTERN.size() and MaterialColors.PATTERN[mat] == 1:
			color.a = mat / 255.0
			if MaterialColors.PATTERN_MASK[mat] == 0:
				continue
			dithered = true
		if prim.type < 3 or prim.type > 10:
			continue
		# z-biased polygons (road markings) always sit on top of their surface
		var layer := Vector2(base_layer + maxi(layers[prim_index], 1 if prim.flags & StuntsShape.PRIM_FLAG_ZBIAS else 0), 0.0)
		var poly := PackedVector3Array()
		for idx in indices:
			poly.append(shape.verts[idx])
		if prim.flags & StuntsShape.PRIM_FLAG_ZBIAS:
			poly = _snap_marking(shape, poly)
		for i in _triangulate(poly):
			var v := poly[i]
			if dithered:
				hatch_verts.append(_to_godot(v))
				hatch_colors.append(color)
				hatch_uvs.append(layer)
			else:
				verts.append(_to_godot(v))
				colors.append(color)
				uvs.append(layer)
	if verts.is_empty() and hatch_verts.is_empty():
		return null
	var mesh := ArrayMesh.new()
	_add_surface(mesh, verts, colors, uvs, _material)
	_add_surface(mesh, hatch_verts, hatch_colors, hatch_uvs, _hatch_material)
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
