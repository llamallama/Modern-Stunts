class_name TrackMesh
extends RefCounted
## Meshes for the track's shapes (roads, scenery, signs, clouds, crash debris, the intro logo; everything
## that is not a car, nor the start truck). Cars and the start truck use ShapeMesh (Chocolate Stunts' rules); the two never share a build or a
## shader, so a change for one cannot move the other. They share only the one camera's projection facts,
## ShapeMesh.SCALE and ShapeMesh.H_STRETCH, which must match for cars and track to line up.
##
## DEVIATIONS from a pure port of the original, all open: the original draws a z-bias polygon right after
## its parent and the polygons in sorted order; this draws with the GPU depth test and per-layer depth
## pulls instead (Coplanar's layers, the layer bias and push constants, the marking lift and snap range).
## The dither hatch follows Chocolate Stunts, not the original's 320x200 pixel pattern, and lines are
## 1/864 of the view height thick.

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
## Terrain shapes sit under roads and buildings that share their plane (a road on a hilltop lies exactly on
## the hill block; the track preview uses hig1-hig3 for multi-tile elements), so they are pushed back one layer.
const BACK_SHAPES := ["high", "hig1", "hig2", "hig3", "lake", "lakc", "goup", "gouo", "goui"]

## Polygons; the first %s is the hatch's uniform line or nothing, the last its fragment code or nothing.
## A polygon shows as transformed_shape_op (seg006) draws it: its cull1 mask has the view sector's bit
## (`view_sector`, -1 within 2 * ts_unk of the camera, where every polygon passes), and then it is
## two-sided (flag 1), or its cull2 mask has the sector's bit, or is_facing_camera; when a polygon fails,
## the z-bias polygons right after it are skipped too. Masks travel as 16-bit halves (low, high).
## CUSTOM0 = own normal towards the side it shows from, two-sided + 2 * cull1 low; UV.y = own cull1 high;
## CUSTOM1 = a vertex of the parent (the polygon before a z-bias run) and whether there is one;
## CUSTOM2 = the parent's normal, two-sided + 2 * cull1 low; UV2.x = the parent's cull1 high;
## UV2.y = own plane offset (normal . first corner); CUSTOM3 = own and parent cull2. Facing is tested
## against the plane with the camera in object space, the same numbers at every corner, so a polygon
## nearly edge-on is shown or hidden whole; a hidden one is moved outside the view.
const SHADER_CODE := """
shader_type spatial;
render_mode unshaded, cull_disabled;
uniform int view_sector = -1;
%sbool has_sector(vec2 mask, int sector) {
	int bit = 31 - sector;
	uint word = uint(bit < 16 ? mask.x : mask.y);
	return ((word >> uint(bit & 15)) & 1u) != 0u;
}
bool shown(vec4 side, float cull1_high, vec2 cull2, float offset, vec3 eye, int sector) {
	int packed = int(side.w);
	if (sector >= 0 && !has_sector(vec2(float(packed >> 1), cull1_high), sector))
		return false;
	if ((packed & 1) != 0)
		return true;
	if (sector >= 0 && has_sector(cull2, sector))
		return true;
	return dot(side.xyz, eye) - offset > 0.0;
}
void vertex() {
	vec3 v = (MODELVIEW_MATRIX * vec4(VERTEX, 1.0)).xyz;
	v -= normalize(v) * UV.x * %s;
	v *= 1.0 - UV.x * %s;
	POSITION = PROJECTION_MATRIX * vec4(v, 1.0);
	POSITION.x *= %s;
	vec3 eye = (inverse(MODELVIEW_MATRIX) * vec4(0.0, 0.0, 0.0, 1.0)).xyz;
	if (!shown(CUSTOM0, UV.y, CUSTOM3.xy, UV2.y, eye, view_sector)
			|| (CUSTOM1.w > 0.5 && !shown(CUSTOM2, UV2.x, CUSTOM3.zw, dot(CUSTOM2.xyz, CUSTOM1.xyz), eye, view_sector)))
		POSITION = vec4(2.0, 2.0, 2.0, 1.0);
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
## pixel hatch, the same rule as on cars but TrackMesh's own copy (a change to ShapeMesh.HATCH_CODE
## leaves the track as it is), with SHADER_CODE: the high mask byte for even rows, the low one for odd
## rows, a pixel painted when bit (7 - (x & 7)) of its row's byte is set. COLOR.a carries the material
## index, the masks are a uniform table.
const HATCH_UNIFORM := "uniform int hatch_masks[129];\n"
const HATCH_CODE := "\tint m = hatch_masks[int(round(COLOR.a * 255.0))];\n\tivec2 p = ivec2(floor(FRAGCOORD.xy));\n\tint b = ((p.y & 1) == 0) ? ((m >> 8) & 255) : (m & 255);\n\tif (((b >> (7 - (p.x & 7))) & 1) == 0) discard;\n"

static var _shaders := {}  # _shader's, by code
var _data: StuntsData
var _cache := {}
var _line_material := ShaderMaterial.new()
var _material := ShaderMaterial.new()
var _hatch_material := ShaderMaterial.new()
## sector_material's copies, by base material and sector.
var _sector_materials := {}


func _init(data: StuntsData) -> void:
	_data = data
	var stretch: String = ShapeMesh.H_STRETCH
	var opaque := _shader(SHADER_CODE % ["", str(LAYER_DEPTH_PUSH), str(LAYER_DEPTH_BIAS), stretch, ""])
	_material.shader = opaque
	var hatch := _shader(SHADER_CODE % [HATCH_UNIFORM, str(LAYER_DEPTH_PUSH), str(LAYER_DEPTH_BIAS), stretch, HATCH_CODE])
	_hatch_material.shader = hatch
	_hatch_material.set_shader_parameter("hatch_masks", PackedInt32Array(MaterialColors.PATTERN_MASK))
	var line := _shader(LINE_SHADER_CODE.replace("LINE_PUSH", str(LAYER_DEPTH_PUSH)).replace("LINE_BIAS", str(LAYER_DEPTH_BIAS)) % [stretch, stretch, stretch])
	_line_material.shader = line


## One Shader per code for every TrackMesh, so a new race does not compile them again.
static func _shader(code: String) -> Shader:
	if not _shaders.has(code):
		var shader := Shader.new()
		shader.code = code
		_shaders[code] = shader
	return _shaders[code]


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


func _build_lines(shape: StuntsShape, paint: int, mask: int) -> ArrayMesh:
	var top_layer := 1
	for layer in Coplanar.analyze(shape):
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
	if marking.size() < 3 or absf(Coplanar.poly_normal(marking).y) < 0.5:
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
		var n := Coplanar.poly_normal(base)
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


## Triangles covering the polygon's outline, as corner indices. The original fills the whole outline
## scanline by scanline (Chocolate's renderer likewise, with several active edges), so a concave outline
## (sofl's and sofr's asphalt where the curve leaves the straight) must not be fanned from its first corner,
## which fills the notch. Convex outlines keep the fan; concave ones are ear-clipped in their plane.
static func _triangulate(poly: PackedVector3Array) -> PackedInt32Array:
	var tris := PackedInt32Array()
	var n := Coplanar.poly_normal(poly)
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


## The original's facing side of a polygon from its first three corners (is_facing_camera), in Godot
## space: Godot's clockwise front, against the cross product. `w` is two-sided (1) + 2 * cull1's low half.
static func _side(prim: Dictionary, poly: PackedVector3Array) -> Vector4:
	var n := Vector3.ZERO
	if poly.size() >= 3:
		n = -(poly[1] - poly[0]).cross(poly[2] - poly[0])
	var two_sided := 1 if prim.flags & StuntsShape.PRIM_FLAG_TWOSIDED else 0
	return Vector4(n.x, n.y, n.z, two_sided + 2 * (prim.cull1 & 0xFFFF))


func _build(shape: StuntsShape, paint: int, base_layer: int) -> ArrayMesh:
	var opaque := {"verts": PackedVector3Array(), "colors": PackedColorArray(), "uvs": PackedVector2Array(), "uv2s": PackedVector2Array(), "c0": PackedFloat32Array(), "c1": PackedFloat32Array(), "c2": PackedFloat32Array(), "c3": PackedFloat32Array()}
	var hatch := opaque.duplicate(true)
	var layers := Coplanar.analyze(shape)
	# the parent of a z-bias run: [vertex, side, cull2, cull1], or [] when it is no polygon
	var parent := []
	for prim_index in shape.prims.size():
		var prim: Dictionary = shape.prims[prim_index]
		var polygon: bool = prim.type >= 3 and prim.type <= 10
		var zbias: bool = (prim.flags & StuntsShape.PRIM_FLAG_ZBIAS) != 0
		var poly := PackedVector3Array()
		if polygon:
			for idx in prim.indices:
				poly.append(_to_godot(shape.verts[idx]))
		var side := _side(prim, poly) if polygon else Vector4.ZERO
		var own_parent := parent if zbias else []
		if not zbias:
			parent = [poly[0], side, prim.cull2, prim.cull1] if polygon and poly.size() > 0 else []
		if not polygon:
			continue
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
		# z-biased polygons (road markings) always sit on top of their surface
		var layer := Vector2(base_layer + maxi(layers[prim_index], 1 if zbias else 0), 0.0)
		var shape_poly := PackedVector3Array()
		for idx in prim.indices:
			shape_poly.append(shape.verts[idx])
		if zbias:
			shape_poly = _snap_marking(shape, shape_poly)
		var has_parent := not own_parent.is_empty()
		var p_vertex: Vector3 = own_parent[0] if has_parent else Vector3.ZERO
		var p_side: Vector4 = own_parent[1] if has_parent else Vector4.ZERO
		var p_cull2: int = own_parent[2] if has_parent else 0
		var p_cull1: int = own_parent[3] if has_parent else 0
		var c0 := [side.x, side.y, side.z, side.w]
		var c1 := [p_vertex.x, p_vertex.y, p_vertex.z, 1.0 if has_parent else 0.0]
		var c2 := [p_side.x, p_side.y, p_side.z, p_side.w]
		var c3 := [prim.cull2 & 0xFFFF, (prim.cull2 >> 16) & 0xFFFF, p_cull2 & 0xFFFF, (p_cull2 >> 16) & 0xFFFF]
		var out: Dictionary = hatch if dithered else opaque
		for i in _triangulate(shape_poly):
			out.verts.append(_to_godot(shape_poly[i]))
			out.colors.append(color)
			out.uvs.append(Vector2(layer.x, (prim.cull1 >> 16) & 0xFFFF))
			out.uv2s.append(Vector2((p_cull1 >> 16) & 0xFFFF, Vector3(side.x, side.y, side.z).dot(poly[0]) if poly.size() > 0 else 0.0))
			out.c0.append_array(c0)
			out.c1.append_array(c1)
			out.c2.append_array(c2)
			out.c3.append_array(c3)
	if opaque.verts.is_empty() and hatch.verts.is_empty():
		return null
	var mesh := ArrayMesh.new()
	_add_surface(mesh, opaque, _material)
	_add_surface(mesh, hatch, _hatch_material)
	return mesh


func _add_surface(mesh: ArrayMesh, data: Dictionary, material: ShaderMaterial) -> void:
	if data.verts.is_empty():
		return
	var arrays := []
	arrays.resize(Mesh.ARRAY_MAX)
	arrays[Mesh.ARRAY_VERTEX] = data.verts
	arrays[Mesh.ARRAY_COLOR] = data.colors
	arrays[Mesh.ARRAY_TEX_UV] = data.uvs
	arrays[Mesh.ARRAY_TEX_UV2] = data.uv2s
	arrays[Mesh.ARRAY_CUSTOM0] = data.c0
	arrays[Mesh.ARRAY_CUSTOM1] = data.c1
	arrays[Mesh.ARRAY_CUSTOM2] = data.c2
	arrays[Mesh.ARRAY_CUSTOM3] = data.c3
	var format := 0
	for shift in [Mesh.ARRAY_FORMAT_CUSTOM0_SHIFT, Mesh.ARRAY_FORMAT_CUSTOM1_SHIFT, Mesh.ARRAY_FORMAT_CUSTOM2_SHIFT, Mesh.ARRAY_FORMAT_CUSTOM3_SHIFT]:
		format |= Mesh.ARRAY_CUSTOM_RGBA_FLOAT << shift
	mesh.add_surface_from_arrays(Mesh.PRIMITIVE_TRIANGLES, arrays, [], {}, format)
	mesh.surface_set_material(mesh.get_surface_count() - 1, material)


## `base` (a polygon surface's material) for a placed shape seen from view sector `sector`; null (the
## base itself, sector -1) within 2 * ts_unk of the camera.
func sector_material(base: Material, sector: int) -> Material:
	if sector < 0 or not base is ShaderMaterial:
		return null
	var key := "%d/%d" % [base.get_instance_id(), sector]
	if not _sector_materials.has(key):
		var m: ShaderMaterial = base.duplicate()
		m.set_shader_parameter("view_sector", sector)
		_sector_materials[key] = m
	return _sector_materials[key]
