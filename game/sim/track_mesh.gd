class_name TrackMesh
extends RefCounted
## Meshes for every shape but cars and the start truck (ShapeMesh); the two
## share only ShapeMesh.SCALE and H_STRETCH, so cars and track line up.

## Deviation: depth test with Coplanar layers pulled towards the camera by this
## fraction of their distance, for the original's list order; only depth moves.
const LAYER_DEPTH_BIAS := 0.00015
## Plus a fixed push in world units: integer vertices leave markings a couple
## of units off their surface.
const LAYER_DEPTH_PUSH := 0.03
## Markings snap onto their surface, then lift this much (shape units).
const MARKING_LIFT := 0.5
## Real markings are at most 10.8 units off their surface; the next distance,
## 40, is polygons that merely carry the z-bias flag.
const MARKING_SNAP_RANGE := 12.0
## The parts of the track a face belongs to (views.set_track_surface).
enum Part { ELEMENT, TERRAIN, FENCE, SIGN }
## CUSTOM1.w is the parent flag, plus PART_UNIT times the face's part, plus
## DRAWING_UNIT times the index of a decal's drawing.
const PART_UNIT := 2
const DRAWING_UNIT := 8
## A decal lies between its face's layer and the layer above (markings).
const DECAL_LAYER := 0.5
## Pieces reach a few units into their neighbours' plane. Where two materials
## meet there, the one with more steps shows; steps stay below DECAL_LAYER.
const JOIN_STEP := 0.1
const JOIN_STEPS := {
	23: 1, 25: 1, 28: 2,  # over asphalt: the pipe's inside, dirt, ice
	32: 1, 35: 2, 36: 3,  # over a road's lightest side: its darker sides
	104: 1, 105: 2,  # over a slope's lightest side: its darker sides
}
## vector_op_unk2's view sectors, 0-31.
const VIEW_SECTORS := 32
## Terrain under roads and buildings in its plane, one layer back; the track
## preview uses hig1-hig3 for multi-tile elements.
const BACK_SHAPES := ["high", "hig1", "hig2", "hig3", "lake", "lakc", "goup", "gouo", "goui"]
const FENCE_SHAPES := ["fenc", "cfen"]
const SIGN_SHAPES := ["sigl", "sigr"]

## Culls as transformed_shape_op (seg006), a z-bias run with its parent; the
## vertex attributes are filled in `_build`, masks as 16-bit halves.
const SHADER_CODE := """
shader_type spatial;
render_mode unshaded, cull_disabled;
//SHADE_DECLARE
SECTOR_DECLARE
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
SECTOR_READ
	vec3 v = (MODELVIEW_MATRIX * vec4(VERTEX, 1.0)).xyz;
	v -= normalize(v) * UV.x * %s;
	v *= 1.0 - UV.x * %s;
	POSITION = PROJECTION_MATRIX * vec4(v, 1.0);
	POSITION.x *= %s;
	vec3 eye = (inverse(MODELVIEW_MATRIX) * vec4(0.0, 0.0, 0.0, 1.0)).xyz;
	if (HIDDEN_TEST!shown(CUSTOM0, UV.y, CUSTOM3.xy, UV2.y, eye, view_sector)
			|| (PARENT_TEST && !shown(CUSTOM2, UV2.x, CUSTOM3.zw, dot(CUSTOM2.xyz, CUSTOM1.xyz), eye, view_sector)))
		POSITION = vec4(2.0, 2.0, 2.0, 1.0);
	//SHADE_VERTEX (MODEL_MATRIX * vec4(VERTEX, 1.0)).xyz
}
void fragment() {
//SHADE_DEPTH
	ALBEDO = COLOR.rgb;
%s//SHADE_END
}
"""

## A track face's culling: one view sector for the whole material.
const FACE_CULLING := {"SECTOR_DECLARE": "uniform int view_sector = -1;", "SECTOR_READ\n": "",
	"HIDDEN_TEST": "", "PARENT_TEST": "(int(CUSTOM1.w) & 1) == 1"}
## A decal's culling reads its drawing's state from TrackDecals' texture.
const DECAL_CULLING := {"SECTOR_DECLARE": """uniform sampler2D drawing_state;
uniform int sectors_row = 0;
uniform int look = 0;
ivec4 state_at(ivec2 at) {
	return ivec4(round(texelFetch(drawing_state, at, 0) * 255.0));
}""", "SECTOR_READ\n": """	int drawing = int(CUSTOM1.w) / DRAWING_UNIT;
	int width = textureSize(drawing_state, 0).x;
	ivec4 state = state_at(ivec2(drawing % width, drawing / width));
	int view_sector = (look == 0 ? state.r : state.g) == 1 ? state_at(ivec2(state.a, sectors_row + look)).r - 1 : -1;
""", "DRAWING_UNIT": "%d" % DRAWING_UNIT, "HIDDEN_TEST": "state.b == 0 || ", "PARENT_TEST": "(int(CUSTOM1.w) & 1) == 1"}

## Deviation: lines are quads 1/864 of the view high along the minor axis;
## UV.x is the depth layer, UV.y the side, CUSTOM0 the other end.
const LINE_SHADER_CODE := """
shader_type spatial;
render_mode unshaded, cull_disabled;
//SHADE_DECLARE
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
	//SHADE_VERTEX (MODEL_MATRIX * vec4(VERTEX, 1.0)).xyz
}
void fragment() {
//SHADE_DEPTH
	ALBEDO = COLOR.rgb;
//SHADE_END
}
"""

## Deviation: Chocolate's full resolution hatch for the 4x4 dither, a copy of
## ShapeMesh's; COLOR.a carries the material index.
const HATCH_UNIFORM := "uniform int hatch_masks[129];\n"
const HATCH_CODE := "\tint m = hatch_masks[int(round(COLOR.a * 255.0))];\n\tivec2 p = ivec2(floor(FRAGCOORD.xy));\n\tint b = ((p.y & 1) == 0) ? ((m >> 8) & 255) : (m & 255);\n\tif (((b >> (7 - (p.x & 7))) & 1) == 0) discard;\n"

var _data: StuntsData
var _cache := {}
var _line_material := ShaderMaterial.new()
var _material := ShaderMaterial.new()
var _hatch_material := ShaderMaterial.new()
## Per base material: its copy for each view sector, null until asked for.
var _sector_materials := {}
var _materials := DrawingShading.Materials.new()
var _plain_materials := {}


func _init(data: StuntsData) -> void:
	_data = data
	var stretch: String = ShapeMesh.H_STRETCH
	_materials.keep(_material, face_code(false, FACE_CULLING))
	_materials.keep(_hatch_material, face_code(true, FACE_CULLING), DrawingShading.Kind.HATCHED)
	_hatch_material.set_shader_parameter("hatch_masks", PackedInt32Array(MaterialColors.PATTERN_MASK))
	_materials.keep(_line_material, LINE_SHADER_CODE.replace("LINE_PUSH", str(LAYER_DEPTH_PUSH)).replace("LINE_BIAS", str(LAYER_DEPTH_BIAS)) % [stretch, stretch, stretch], DrawingShading.Kind.LINES)


## The faces' shader, `dithered` with the hatch, culled by `culling`
## (FACE_CULLING or DECAL_CULLING).
static func face_code(dithered: bool, culling: Dictionary) -> String:
	var code := SHADER_CODE % [HATCH_UNIFORM if dithered else "", str(LAYER_DEPTH_PUSH), str(LAYER_DEPTH_BIAS), ShapeMesh.H_STRETCH, HATCH_CODE if dithered else ""]
	for token: String in culling:
		code = code.replace(token, culling[token])
	return code


## Gives every drawing material the stage (ViewRegistry.shading) for the
## view of `seat`; {} for none.
func set_shading(stage: Dictionary, seat: int) -> void:
	_materials.set_shading(stage, seat)


static func part_of(shape_name: String) -> Part:
	if shape_name in BACK_SHAPES:
		return Part.TERRAIN
	if shape_name in FENCE_SHAPES:
		return Part.FENCE
	return Part.SIGN if shape_name in SIGN_SHAPES else Part.ELEMENT


## Every solid face's material through `surface` (ViewRegistry.track_surface)
## for the view of `seat`; {} for none.
func set_surface(surface: Dictionary, seat: int) -> void:
	_materials.set_surface(surface, seat)


## A copy of `base` that never takes the shading stage (the clouds').
func plain_material(base: Material) -> Material:
	var code := _materials.code_of(base)
	if code.is_empty():
		return base
	if not _plain_materials.has(base):
		var plain: ShaderMaterial = base.duplicate()
		plain.shader = DrawingShading.shader(code)
		_plain_materials[base] = plain
	return _plain_materials[base]


## Lines are 1 / div of the view high (x for lines nearer upright); 864 in
## the race.
func set_line_div(div: Vector2) -> void:
	_line_material.set_shader_parameter("line_div", div)


## Null without polygons.
func get_mesh(shape_name: String, paint: int) -> ArrayMesh:
	var key := "%s/%d" % [shape_name, paint]
	if _cache.has(key):
		return _cache[key]
	var mesh := _build(shape_name, paint)
	_cache[key] = mesh
	return mesh


## get_mesh's surfaces as one mesh each, so each takes its own material.
func surface_meshes(shape_name: String, paint: int) -> Array[ArrayMesh]:
	var key := "%s/%d/surfaces" % [shape_name, paint]
	if _cache.has(key):
		return _cache[key]
	var meshes: Array[ArrayMesh] = []
	var surfaces := _surfaces(shape_name, paint)
	for i in surfaces.size():
		if not surfaces[i].verts.is_empty():
			var mesh := ArrayMesh.new()
			add_surface(mesh, surfaces[i], _hatch_material if i == 1 else _material)
			meshes.append(mesh)
	_cache[key] = meshes
	return meshes


## Whether prim `prim_index` of the shape is a polygon drawn in `paint`.
func draws_face(shape_name: String, paint: int, prim_index: int) -> bool:
	var faces := _faces_of(shape_name, paint)
	return prim_index >= 0 and prim_index < faces.size() and faces[prim_index] != null


## Whether each of `paints` draws prim `prim_index` of the shape alike.
func draws_face_alike(shape_name: String, paints: Array, prim_index: int) -> bool:
	var face: Variant = _faces_of(shape_name, paints[0])[prim_index]
	return paints.all(func(paint: int) -> bool: return _faces_of(shape_name, paint)[prim_index] == face)


## Prim `prim_index` as drawn, for a decal on it, in the drawing's space:
## its normal, its flat parts (_add_face), a layer above, its attributes.
func decal_face(shape_name: String, paint: int, prim_index: int) -> Dictionary:
	var face: Dictionary = _faces_of(shape_name, paint)[prim_index]
	var drawn := PackedVector3Array()
	for corner: Vector3 in face.corners:
		drawn.append(_to_godot(corner))
	return {"normal": Coplanar.poly_normal(drawn), "parts": _flat_parts(drawn, triangulate(face.corners)), "dithered": face.dithered,
		"alpha": face.color.a, "uv": Vector2(face.layer + DECAL_LAYER, face.uv_y),
		"uv2": face.uv2, "c0": face.c0, "c1": face.c1, "c2": face.c2, "c3": face.c3}


## The polygons that `triangles` of `corners` make up, where each triangle of a
## fan joins the one before it when they lie on one plane.
static func _flat_parts(corners: PackedVector3Array, triangles: PackedInt32Array) -> Array[PackedVector3Array]:
	var parts: Array[PackedVector3Array] = []
	var first := -1
	var last := -1
	for i in range(0, triangles.size(), 3):
		var next := corners[triangles[i + 2]]
		if triangles[i] == first and triangles[i + 1] == last \
				and Plane(parts[-1][0], parts[-1][1], parts[-1][2]).has_point(next):
			parts[-1].append(next)
		else:
			parts.append(PackedVector3Array([corners[triangles[i]], corners[triangles[i + 1]], next]))
		first = triangles[i]
		last = triangles[i + 2]
	return parts


func _faces_of(shape_name: String, paint: int) -> Array:
	var key := "%s/%d/faces" % [shape_name, paint]
	if not _cache.has(key):
		_cache[key] = _faces(shape_name, paint)
	return _cache[key]


## The distinct view sector masks of a shape's lines, one mesh each.
func line_masks(shape_name: String) -> Array[int]:
	var masks: Array[int] = []
	var shape: StuntsShape = _data.shapes.get(shape_name)
	if shape != null:
		for prim in shape.prims:
			if prim.type == StuntsShape.PRIM_LINE and not masks.has(prim.cull1):
				masks.append(prim.cull1)
	return masks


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
		var color := material_color((materials[mini(paint, materials.size() - 1)] if materials.size() > 0 else 0))
		var a := _to_godot(shape.verts[prim.indices[0]])
		var b := _to_godot(shape.verts[prim.indices[1]])
		# the far end's side is negated: its direction is reversed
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


## A marking's corners (shape units) as the track draws them: each onto the
## nearest flat-ish polygon's plane within range, a hair above it.
static func snap_marking(shape: StuntsShape, marking: PackedVector3Array) -> PackedVector3Array:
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
		if not StuntsShape.is_polygon(prim.type) or prim.flags & StuntsShape.PRIM_FLAG_ZBIAS:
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


## The material that `paint` gives a polygon; the brake lights (0x2D) show as
## the unlit 0x2E.
static func material_of(prim: Dictionary, paint: int) -> int:
	var materials: PackedByteArray = prim.materials
	var mat := materials[mini(paint, materials.size() - 1)] if materials.size() > 0 else 0
	return 0x2E if mat == 0x2D else mat


## Two axes across `normal` and the normal itself, as a basis's x, y and z.
static func axes_across(normal: Vector3) -> Basis:
	var side := (Vector3.UP if absf(normal.y) < 0.9 else Vector3.RIGHT).cross(normal).normalized()
	return Basis(side, normal.cross(side), normal)


## Concave outlines (sofl, sofr) are ear-clipped: the original fills the
## outline by scanline, which a fan from the first corner would not match.
static func triangulate(poly: PackedVector3Array) -> PackedInt32Array:
	var tris := PackedInt32Array()
	var n := Coplanar.poly_normal(poly)
	var axes := axes_across(n)
	var pts := PackedVector2Array()
	for p in poly:
		pts.append(Vector2(p.dot(axes.x), p.dot(axes.y)))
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


## Through material_color_list.
func material_color(material: int) -> Color:
	var index: int = MaterialColors.PALETTE_INDEX[material] if material < MaterialColors.PALETTE_INDEX.size() else material
	return _data.palette[index & 0xFF]


## is_facing_camera's normal from the first three corners (negated: Godot's
## front is clockwise); w is two-sided + 2 * cull1's low half.
static func _side(prim: Dictionary, poly: PackedVector3Array) -> Vector4:
	var n := Vector3.ZERO
	if poly.size() >= 3:
		n = -(poly[1] - poly[0]).cross(poly[2] - poly[0])
	var two_sided := 1 if prim.flags & StuntsShape.PRIM_FLAG_TWOSIDED else 0
	return Vector4(n.x, n.y, n.z, two_sided + 2 * (prim.cull1 & 0xFFFF))


func _build(shape_name: String, paint: int) -> ArrayMesh:
	var surfaces := _surfaces(shape_name, paint)
	if surfaces[0].verts.is_empty() and surfaces[1].verts.is_empty():
		return null
	var mesh := ArrayMesh.new()
	add_surface(mesh, surfaces[0], _material)
	add_surface(mesh, surfaces[1], _hatch_material)
	return mesh


## The polygons' vertex arrays: [opaque, hatch].
func _surfaces(shape_name: String, paint: int) -> Array[Dictionary]:
	var out: Array[Dictionary] = [empty_arrays(), empty_arrays()]
	for face: Variant in _faces(shape_name, paint):
		if face != null:
			_add_face(out, face, face.corners, face.color, face.layer)
	return out


## Per prim of the shape in `paint`, how its polygon is drawn: {corners (shape
## units, as drawn), color, dithered, layer, attributes}; null draws nothing.
func _faces(shape_name: String, paint: int) -> Array:
	var shape: StuntsShape = _data.shapes.get(shape_name)
	if shape == null:
		return []
	var base_layer := -1 if shape_name in BACK_SHAPES else 0
	var part := part_of(shape_name)
	var faces := []
	var layers := Coplanar.analyze(shape)
	# a z-bias run's parent: [vertex, side, cull2, cull1], [] for no polygon
	var parent := []
	for prim_index in shape.prims.size():
		faces.append(null)
		var prim: Dictionary = shape.prims[prim_index]
		var polygon: bool = StuntsShape.is_polygon(prim.type)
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
		var mat := material_of(prim, paint)
		var color := material_color(mat)
		color.a = mat / 255.0
		var dithered := false
		if mat < MaterialColors.PATTERN.size() and MaterialColors.PATTERN[mat] == 1:
			if MaterialColors.PATTERN_MASK[mat] == 0:
				continue
			dithered = true
		# z-biased polygons (road markings) sit on top of their surface
		var layer: float = base_layer + maxi(layers[prim_index], 1 if zbias else 0) + JOIN_STEP * JOIN_STEPS.get(mat, 0)
		var shape_poly := PackedVector3Array()
		for idx in prim.indices:
			shape_poly.append(shape.verts[idx])
		if zbias:
			shape_poly = snap_marking(shape, shape_poly)
		var has_parent := not own_parent.is_empty()
		var p_vertex: Vector3 = own_parent[0] if has_parent else Vector3.ZERO
		var p_side: Vector4 = own_parent[1] if has_parent else Vector4.ZERO
		var p_cull2: int = own_parent[2] if has_parent else 0
		var p_cull1: int = own_parent[3] if has_parent else 0
		faces[prim_index] = {
			"corners": shape_poly, "color": color, "dithered": dithered, "layer": layer,
			"uv_y": float((prim.cull1 >> 16) & 0xFFFF),
			"uv2": Vector2((p_cull1 >> 16) & 0xFFFF, Vector3(side.x, side.y, side.z).dot(poly[0]) if poly.size() > 0 else 0.0),
			"c0": [side.x, side.y, side.z, side.w],
			"c1": [p_vertex.x, p_vertex.y, p_vertex.z, (1.0 if has_parent else 0.0) + PART_UNIT * part],
			"c2": [p_side.x, p_side.y, p_side.z, p_side.w],
			"c3": [prim.cull2 & 0xFFFF, (prim.cull2 >> 16) & 0xFFFF, p_cull2 & 0xFFFF, (p_cull2 >> 16) & 0xFFFF],
		}
	return faces


## `corners` (shape units, on `face`'s plane) as `face` draws, with `color`
## and depth `layer`, into out [opaque, hatch].
func _add_face(out: Array[Dictionary], face: Dictionary, corners: PackedVector3Array, color: Color, layer: float) -> void:
	var arrays: Dictionary = out[1] if face.dithered else out[0]
	for i in triangulate(corners):
		arrays.verts.append(_to_godot(corners[i]))
		arrays.colors.append(color)
		arrays.uvs.append(Vector2(layer, face.uv_y))
		arrays.uv2s.append(face.uv2)
		arrays.c0.append_array(face.c0)
		arrays.c1.append_array(face.c1)
		arrays.c2.append_array(face.c2)
		arrays.c3.append_array(face.c3)


static func empty_arrays() -> Dictionary:
	return {"verts": PackedVector3Array(), "colors": PackedColorArray(), "uvs": PackedVector2Array(), "uv2s": PackedVector2Array(), "c0": PackedFloat32Array(), "c1": PackedFloat32Array(), "c2": PackedFloat32Array(), "c3": PackedFloat32Array()}


## Each triangle's normal at its three corners, on either side of its plane.
static func _normals(verts: PackedVector3Array) -> PackedVector3Array:
	var out := PackedVector3Array()
	out.resize(verts.size())
	for i in range(0, verts.size(), 3):
		var normal := (verts[i + 1] - verts[i]).cross(verts[i + 2] - verts[i]).normalized()
		for corner in 3:
			out[i + corner] = normal
	return out


static func add_surface(mesh: ArrayMesh, data: Dictionary, material: Material) -> void:
	if data.verts.is_empty():
		return
	var arrays := []
	arrays.resize(Mesh.ARRAY_MAX)
	arrays[Mesh.ARRAY_VERTEX] = data.verts
	arrays[Mesh.ARRAY_NORMAL] = _normals(data.verts)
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


## `base` for view sector `sector`; null (the base itself) for sector -1,
## within 2 * ts_unk of the camera, where every polygon passes.
func sector_material(base: Material, sector: int) -> Material:
	if sector < 0 or not base is ShaderMaterial:
		return null
	if not _sector_materials.has(base):
		var by_sector: Array[Material] = []
		by_sector.resize(VIEW_SECTORS)
		_sector_materials[base] = by_sector
	var copies: Array[Material] = _sector_materials[base]
	if copies[sector] == null:
		var m: ShaderMaterial = base.duplicate()
		m.set_shader_parameter("view_sector", sector)
		_materials.keep_like(m, base)
		copies[sector] = m
	return copies[sector]
