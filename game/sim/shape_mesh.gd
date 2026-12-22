class_name ShapeMesh
extends RefCounted
## Meshes of cars and the start truck by Chocolate Stunts' depth rules (see
## TrackMesh for the rest).

## Original units to Godot's: a tile is 10.24. Z is negated (left-handed).
const SCALE := 0.01
## set_projection(35, 33, 320, 200): half-angles 99 and 93 /1024 shown at 4:3,
## so x stretches by cot(99) * (4 / 3) / cot(93).
const CAMERA_FOV := 65.39
## cot(99 units) * 4 / 3, which the projection's [1][1] divides.
const STRETCH := 1.91878
## STRETCH over the projection's [1][1]: 1.2316 at fov 65.39, less for the
## cockpit's narrower view (DriveCamera.apply_view).
const H_STRETCH := "(%s / abs(PROJECTION_MATRIX[1][1]))" % [STRETCH]
## preRender_wheel's 14-bit ring point coefficients and hub size.
const WHEEL_SIDE := 0x393E / 16384.0
const WHEEL_DIAGONAL := 0x2D41 / 16384.0
const WHEEL_HUB := 0x2500 / 16384.0
const WHEEL_POINTS := 16
## Corners of a wheel quad's two triangles.
const QUAD_CORNERS: Array[int] = [0, 1, 2, 0, 2, 3]
## The engine's smallest surface box side (CMP_EPSILON).
const BOUNDS_EPSILON := 0.00001
## HyperVision is per-pixel depth, so only decals and wheel parts get ranks,
## each nearer by RANK_EPSILON (about 17 FLT_EPSILON) of depth.
const RANK_EPSILON := 2.0e-6
const DECAL_RANKS := 50.0
const LAYER_DEPTH_BIAS := RANK_EPSILON
const LAYER_DEPTH_PUSH := 0.0

## Dither in full resolution pixels as Chocolate's pattern_row, not 320x200;
## COLOR.a is the material (a mask in UV lost bits to half precision).
const HATCH_CODE := "\tint m = hatch_masks[int(round(COLOR.a * 255.0))];\n\tivec2 p = ivec2(floor(FRAGCOORD.xy));\n\tint b = ((p.y & 1) == 0) ? ((m >> 8) & 255) : (m & 255);\n\tif (((b >> (7 - (p.x & 7))) & 1) == 0) discard;\n"

## The most edges of a decal's parent that the clip reads.
const MAX_PARENT_EDGES := 12

## HyperVision's family rule for z-bias decals: `project` 1 puts it on its
## parent's plane inside its edges, 0 depth tests it 1.0001 nearer.
const DECAL_SHADER_CODE := """
shader_type spatial;
render_mode unshaded, cull_disabled;
//SHADE_DECLARE
uniform int hatch_masks[129];
uniform sampler2D parent_tex : filter_nearest;
uniform float project = 1.0;
varying vec3 on_plane;
varying flat float parent_row;
// float c of entry k in its row, from the RGBA8 texel holding its bytes
float parent_value(int k, int c, int row) {
	uvec4 b = uvec4(round(texelFetch(parent_tex, ivec2(4 * k + c, row), 0) * 255.0));
	return uintBitsToFloat(b.r | (b.g << 8u) | (b.b << 16u) | (b.a << 24u));
}
void vertex() {
	vec3 cam = (inverse(MODEL_MATRIX) * vec4(INV_VIEW_MATRIX[3].xyz, 1.0)).xyz;
	vec4 pp = CUSTOM0;
	vec4 op = CUSTOM2;
	bool front = (dot(pp.xyz, cam) - pp.w > 0.0 || CUSTOM1.y > 0.5) && (dot(op.xyz, cam) - op.w > 0.0 || CUSTOM1.z > 0.5);
	vec3 v = VERTEX;
	if (project > 0.5) {
		vec3 dir = VERTEX - cam;
		float den = dot(pp.xyz, dir);
		if (abs(den) > 1e-9) {
			v = cam + dir * ((pp.w - dot(pp.xyz, cam)) / den);
		}
	}
	on_plane = v;
	parent_row = CUSTOM1.x;
	vec3 w = (MODELVIEW_MATRIX * vec4(v, 1.0)).xyz;
	w *= 1.0 - UV.x * %s;
	POSITION = PROJECTION_MATRIX * vec4(w, 1.0);
	POSITION.x *= %s;
	if (!front) {
		POSITION = vec4(2.0, 2.0, 2.0, 1.0);
	}
	//SHADE_VERTEX (MODEL_MATRIX * vec4(v, 1.0)).xyz
}
void fragment() {
//SHADE_DEPTH
	if (project > 0.5) {
		int row = int(round(parent_row));
		int count = int(parent_value(0, 0, row));
		for (int i = 0; i < %s; i++) {
			if (i >= count) {
				break;
			}
			vec4 e = vec4(parent_value(i + 1, 0, row), parent_value(i + 1, 1, row),
				parent_value(i + 1, 2, row), parent_value(i + 1, 3, row));
			if (dot(e.xyz, on_plane) + e.w < -0.0002) {
				discard;
			}
		}
	}
	if (COLOR.a < 0.9) {
%s	}
	ALBEDO = COLOR.rgb;
//SHADE_END
}
"""

const SHADER_CODE := """
shader_type spatial;
render_mode unshaded, cull_disabled;
//SHADE_DECLARE
uniform int hatch_masks[129];
void vertex() {
	vec3 v = (MODELVIEW_MATRIX * vec4(VERTEX, 1.0)).xyz;
	v -= normalize(v) * UV.x * %s;
	v *= 1.0 - UV.x * %s;
	POSITION = PROJECTION_MATRIX * vec4(v, 1.0);
	POSITION.x *= %s;
	//SHADE_VERTEX (MODEL_MATRIX * vec4(VERTEX, 1.0)).xyz
}
void fragment() {
//SHADE_DEPTH
	ALBEDO = COLOR.rgb;
%s//SHADE_END
}
"""

## Lines are quads 1 / line_div of the view high along the minor axis; UV.x is
## the rank, UV.y the side, CUSTOM0 the other end.
const LINE_SHADER_CODE := """
shader_type spatial;
render_mode unshaded, cull_disabled;
//SHADE_DECLARE
uniform vec2 line_div = vec2(864.0, 864.0);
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
	vec3 d = a * (1.0 - UV.x * LINE_BIAS);
	a = d;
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

## Spheres as hires_draw_sphere: a camera-facing disc at the centre's depth;
## UV is the corner (-1..1), CUSTOM0 = (radius, rank).
const SPHERE_SHADER_CODE := """
shader_type spatial;
render_mode unshaded, cull_disabled;
//SHADE_DECLARE
void vertex() {
	vec3 c = (MODELVIEW_MATRIX * vec4(VERTEX, 1.0)).xyz;
	c.xy += UV * CUSTOM0.x;
	c *= 1.0 - CUSTOM0.y * %s;
	POSITION = PROJECTION_MATRIX * vec4(c, 1.0);
	POSITION.x *= %s;
	//SHADE_VERTEX (INV_VIEW_MATRIX * vec4(c, 1.0)).xyz
}
void fragment() {
	if (dot(UV, UV) > 1.0) discard;
//SHADE_DEPTH
	ALBEDO = COLOR.rgb;
//SHADE_END
}
"""

var _data: StuntsData
## Plugins' colours of materials past the original's list (CarPaint).
static var plugin_colors := {}
static var _wheel_corners := _wheel_quad_corners()
var _material := ShaderMaterial.new()
var _decal_code: String
var _blend_material := ShaderMaterial.new()
var _sphere_material := ShaderMaterial.new()
var _material_cull := ShaderMaterial.new()
var _blend_material_cull := ShaderMaterial.new()
var _car_line_material := ShaderMaterial.new()
var _materials := DrawingShading.Materials.new()


## DECAL_SHADER_CODE with its slots filled.
static func decal_shader_code() -> String:
	return DECAL_SHADER_CODE % [str(LAYER_DEPTH_BIAS), H_STRETCH, str(MAX_PARENT_EDGES), HATCH_CODE]


## Whether a material is dithered with an empty mask, so it is never drawn.
static func is_see_through(mat: int) -> bool:
	return mat < MaterialColors.PATTERN.size() and MaterialColors.PATTERN[mat] == 1 \
			and MaterialColors.PATTERN_MASK[mat] == 0


## H_STRETCH for `camera`, which Camera3D.unproject_position does not know.
static func horizontal_stretch(camera: Camera3D) -> float:
	return STRETCH / absf(camera.get_camera_projection()[1][1])


func _init(data: StuntsData) -> void:
	_data = data
	var opaque := SHADER_CODE % [str(LAYER_DEPTH_PUSH), str(LAYER_DEPTH_BIAS), H_STRETCH, ""]
	_materials.keep(_material, opaque, DrawingShading.Kind.SHAPES)
	var blend := SHADER_CODE % [str(LAYER_DEPTH_PUSH), str(LAYER_DEPTH_BIAS), H_STRETCH, HATCH_CODE]
	_materials.keep(_blend_material, blend, DrawingShading.Kind.SHAPES)
	# transformed_shape_op skips a polygon facing away unless it is two-sided
	_materials.keep(_material_cull, opaque.replace("cull_disabled", "cull_back"), DrawingShading.Kind.SHAPES)
	_materials.keep(_blend_material_cull, blend.replace("cull_disabled", "cull_back"), DrawingShading.Kind.SHAPES)
	var masks := PackedInt32Array(MaterialColors.PATTERN_MASK)
	_blend_material.set_shader_parameter("hatch_masks", masks)
	_blend_material_cull.set_shader_parameter("hatch_masks", masks)
	var line := LINE_SHADER_CODE.replace("LINE_BIAS", str(LAYER_DEPTH_BIAS)) % [H_STRETCH, H_STRETCH, H_STRETCH]
	# the car's lines are one 320x200 pixel thick
	_materials.keep(_car_line_material, line, DrawingShading.Kind.LINES)
	_car_line_material.set_shader_parameter("line_div", Vector2(240.0, 200.0))
	_decal_code = decal_shader_code()
	_materials.keep(_sphere_material, SPHERE_SHADER_CODE % [str(LAYER_DEPTH_BIAS), H_STRETCH], DrawingShading.Kind.SPHERES)


## Gives every drawing material the stage (ViewRegistry.shading) for the
## view of `seat`; {} for none.
func set_shading(stage: Dictionary, seat: int) -> void:
	_materials.set_shading(stage, {}, seat)


## Not cached: a car's lines follow its moving wheel vertices.
func build_lines(shape: StuntsShape, paint: int) -> ArrayMesh:
	var verts := PackedVector3Array()
	var colors := PackedColorArray()
	var uvs := PackedVector2Array()
	var others := PackedFloat32Array()
	for prim_index in shape.prims.size():
		var prim: Dictionary = shape.prims[prim_index]
		if prim.type != StuntsShape.PRIM_LINE:
			continue
		var rank := DECAL_RANKS if prim.flags & StuntsShape.PRIM_FLAG_ZBIAS else 0.0
		var materials: PackedByteArray = prim.materials
		var color := material_color((materials[mini(paint, materials.size() - 1)] if materials.size() > 0 else 0))
		var a := to_scene(shape.verts[prim.indices[0]])
		var b := to_scene(shape.verts[prim.indices[1]])
		# the far end's side is negated: its direction is reversed
		for corner in [[a, b, 1.0], [a, b, -1.0], [b, a, -1.0], [a, b, -1.0], [b, a, 1.0], [b, a, -1.0]]:
			verts.append(corner[0])
			colors.append(color)
			uvs.append(Vector2(rank, corner[2]))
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
	mesh.surface_set_material(0, _car_line_material)
	return mesh


## (normal, distance), the normal against Newell's: Godot's front is clockwise.
func _plane_facing_viewer(poly: PackedVector3Array) -> Vector4:
	var n := -_poly_normal(poly)
	return Vector4(n.x, n.y, n.z, n.dot(poly[0]))


## Per edge (normal, offset), normal . p + offset >= 0 inside.
func _inward_edges(poly: PackedVector3Array) -> Array:
	var n := _poly_normal(poly)
	var center := Vector3.ZERO
	for v in poly:
		center += v
	center /= poly.size()
	var out: Array = []
	if n == Vector3.ZERO:
		return out
	for i in poly.size():
		var a := poly[i]
		var b := poly[(i + 1) % poly.size()]
		var e := n.cross(b - a)
		if e.length() < 1e-9:
			continue
		e = e.normalized()
		if e.dot(center - a) < 0.0:
			e = -e
		out.append(Vector4(e.x, e.y, e.z, -e.dot(a)))
	return out


## The original's left-handed point as the scene draws it, without the scale.
static func flip_z(v: Vector3) -> Vector3:
	return Vector3(v.x, v.y, -v.z)


## A shape point in scene units.
static func to_scene(v: Vector3) -> Vector3:
	return flip_z(v) * SCALE


func _poly_normal(poly: PackedVector3Array) -> Vector3:
	var n := Vector3.ZERO
	for i in poly.size():
		var a := poly[i]
		var b := poly[(i + 1) % poly.size()]
		n.x += (a.y - b.y) * (a.z + b.z)
		n.y += (a.z - b.z) * (a.x + b.x)
		n.z += (a.x - b.x) * (a.y + b.y)
	return n.normalized() if n.length() > 1e-6 else Vector3.ZERO


## Through material_color_list, or a plugin's colour past its end.
func material_color(material: int) -> Color:
	if material >= MaterialColors.PALETTE_INDEX.size() and plugin_colors.has(material):
		return Color(plugin_colors[material], 1.0)  # alpha marks dither in decals
	var index: int = MaterialColors.PALETTE_INDEX[material] if material < MaterialColors.PALETTE_INDEX.size() else material
	return _data.palette[index & 0xFF]


## A car body without its wheels; brake lights (0x2D) as 0x2F braking, else
## 0x2E (backlights_paint_override).
func build(shape: StuntsShape, paint: int, braking := false) -> ArrayMesh:
	return _build(shape, paint, 0x2F if braking else 0x2E)


## run_car_menu passes 0x2D, the shape's own material.
func build_with_backlight(shape: StuntsShape, paint: int, backlight: int) -> ArrayMesh:
	return _build(shape, paint, backlight)


## Car lines are height / div.y and (height / width) / div.x thick; the race
## keeps 240 x 200.
func set_car_line_div(div: Vector2) -> void:
	_car_line_material.set_shader_parameter("line_div", div)


## is_facing_camera per wheel as a bit mask: set when the first cap is nearer.
## Not projected, as a point level with the camera has no place on screen.
func wheel_facing(shape: StuntsShape, car: Transform3D, camera: Camera3D) -> int:
	var mask := 0
	var wheel := 0
	var eye := car.affine_inverse() * camera.get_camera_transform().origin / SCALE
	for prim in shape.prims:
		if prim.type != StuntsShape.PRIM_WHEEL:
			continue
		var center := flip_z(shape.verts[prim.indices[0]])
		var a := flip_z(shape.verts[prim.indices[1]]) - center
		var b := flip_z(shape.verts[prim.indices[2]]) - center
		if a.cross(b).dot(center - eye) > 0.0:
			mask |= 1 << wheel
		wheel += 1
	return mask


## The wheels seen from `facing`. An empty mesh is built with its colours;
## later calls move its vertices only, so clear it for another shape or paint.
func update_wheels(mesh: ArrayMesh, shape: StuntsShape, paint: int, facing: int) -> void:
	var points := PackedVector3Array()
	var verts := PackedVector3Array()
	var materials := PackedInt32Array()
	for prim in shape.prims:
		if prim.type != StuntsShape.PRIM_WHEEL:
			continue
		var own: PackedByteArray = prim.materials
		materials.append(own[mini(paint, own.size() - 1)] if own.size() > 0 else 0)
		var first := points.size()
		_add_wheel_points(shape, prim.indices, (facing >> (materials.size() - 1)) & 1 == 1, points)
		for corner in _wheel_corners:
			verts.append(points[first + corner])
	if verts.is_empty():
		mesh.clear_surfaces()
		return
	if mesh.get_surface_count() == 0:
		var arrays := []
		arrays.resize(Mesh.ARRAY_MAX)
		arrays[Mesh.ARRAY_VERTEX] = verts
		_paint_wheels(materials, arrays)
		mesh.add_surface_from_arrays(Mesh.PRIMITIVE_TRIANGLES, arrays)
		# hires_draw_wheel: per-vertex depth, tread, rim, hub, the later winning ties
		mesh.surface_set_material(0, _material)
	else:
		# without normals the vertex stream holds only the positions
		mesh.surface_update_vertex_region(0, 0, verts.to_byte_array())
	mesh.custom_aabb = _bounds(points)


## The box the engine gives a surface whose corners are `points` (each is
## one), which a vertex update leaves as it was.
static func _bounds(points: PackedVector3Array) -> AABB:
	var low := points[0]
	var high := points[0]
	for v in points:
		low = low.min(v)
		high = high.max(v)
	return AABB(low, (high - low).max(Vector3.ONE * BOUNDS_EPSILON))


func _build(shape: StuntsShape, paint: int, backlight := 0x2E) -> ArrayMesh:
	var parent_layer := 0.0
	var decals_of_parent := 0.0
	var verts := PackedVector3Array()
	var colors := PackedColorArray()
	var uvs := PackedVector2Array()
	var blend_verts := PackedVector3Array()
	var blend_colors := PackedColorArray()
	var blend_uvs := PackedVector2Array()
	var sph_verts := PackedVector3Array()
	var sph_colors := PackedColorArray()
	var sph_uvs := PackedVector2Array()
	var sph_radius := PackedFloat32Array()
	var one_verts := PackedVector3Array()
	var one_colors := PackedColorArray()
	var one_uvs := PackedVector2Array()
	var oneblend_verts := PackedVector3Array()
	var oneblend_colors := PackedColorArray()
	var oneblend_uvs := PackedVector2Array()
	var parent := PackedVector3Array()  # the last primitive without z-bias
	var parent_valid := false
	var parent_two_sided := 0.0
	var parent_edges: Array = []  # per parent: inward edge planes
	var parent_row := -1
	var d_verts := PackedVector3Array()
	var d_colors := PackedColorArray()
	var d_uvs := PackedVector2Array()
	var d_uvs_own := PackedVector2Array()  # DECAL_RANKS nearer
	var d_plane := PackedFloat32Array()
	var d_own := PackedFloat32Array()
	var d_info := PackedFloat32Array()
	for prim_index in shape.prims.size():
		var prim: Dictionary = shape.prims[prim_index]
		var indices: PackedInt32Array = prim.indices
		var materials: PackedByteArray = prim.materials
		var mat := materials[mini(paint, materials.size() - 1)] if materials.size() > 0 else 0
		if mat == CarPaint.LIGHTS:
			mat = backlight
		var color := material_color(mat)
		# dithered: the hatch leaves the unpainted pixels out
		var blended := false
		var attached: bool = (prim.flags & StuntsShape.PRIM_FLAG_ZBIAS) != 0
		if is_see_through(mat):
			if not attached:
				parent_valid = false
			continue
		if mat < MaterialColors.PATTERN.size() and MaterialColors.PATTERN[mat] == 1:
			blended = true
			color.a = mat / 255.0
		if not attached and not StuntsShape.is_polygon(prim.type):
			parent_valid = false  # no polygon pixels for a decal
		if prim.type == StuntsShape.PRIM_SPHERE:
			var c := to_scene(shape.verts[indices[0]])
			var rad := (shape.verts[indices[0]] - shape.verts[indices[1]]).length() * SCALE
			for corner in [Vector2(-1, -1), Vector2(1, -1), Vector2(1, 1), Vector2(-1, -1), Vector2(1, 1), Vector2(-1, 1)]:
				sph_verts.append(c)
				sph_colors.append(color)
				sph_uvs.append(corner)
				sph_radius.append_array([rad, DECAL_RANKS if attached else 0.0, 0.0])
			continue
		if not StuntsShape.is_polygon(prim.type):
			continue
		var layer := Vector2(0.0 if not attached else parent_layer + 1.0 + decals_of_parent, 0.0)
		var poly := PackedVector3Array()
		for idx in indices:
			poly.append(to_scene(shape.verts[idx]))
		if attached and parent_valid:
			decals_of_parent += 1.0
			layer.x += 1.0
			var plane := _plane_facing_viewer(parent)
			var own := _plane_facing_viewer(poly)
			var own_two_sided := 1.0 if (prim.flags & StuntsShape.PRIM_FLAG_TWOSIDED) != 0 else 0.0
			for k in range(1, poly.size() - 1):
				for v in [poly[0], poly[k], poly[k + 1]]:
					d_verts.append(v)
					d_colors.append(color)
					d_uvs.append(layer)
					d_uvs_own.append(layer + Vector2(DECAL_RANKS, 0.0))
					d_plane.append_array([plane.x, plane.y, plane.z, plane.w])
					d_own.append_array([own.x, own.y, own.z, own.w])
					d_info.append_array([float(parent_row), parent_two_sided, own_two_sided, 0.0])
			continue
		if attached:
			# no drawn parent polygon: the ordinary depth test, 1.0001 nearer
			layer.x = DECAL_RANKS
		else:
			parent = poly
			parent_layer = layer.x
			decals_of_parent = 0.0
			parent_valid = true
			parent_two_sided = 1.0 if (prim.flags & StuntsShape.PRIM_FLAG_TWOSIDED) != 0 else 0.0
			parent_edges.append(_inward_edges(poly))
			parent_row = parent_edges.size() - 1
		var one_sided: bool = (prim.flags & StuntsShape.PRIM_FLAG_TWOSIDED) == 0
		for k in range(1, poly.size() - 1):
			for v in [poly[0], poly[k], poly[k + 1]]:
				if blended:
					if one_sided:
						oneblend_verts.append(v)
						oneblend_colors.append(color)
						oneblend_uvs.append(layer)
					else:
						blend_verts.append(v)
						blend_colors.append(color)
						blend_uvs.append(layer)
				elif one_sided:
					one_verts.append(v)
					one_colors.append(color)
					one_uvs.append(layer)
				else:
					verts.append(v)
					colors.append(color)
					uvs.append(layer)
	if verts.is_empty() and blend_verts.is_empty() and one_verts.is_empty() and oneblend_verts.is_empty() and sph_verts.is_empty() and d_verts.is_empty():
		return null
	var mesh := ArrayMesh.new()
	_add_surface(mesh, verts, colors, uvs, _material)
	_add_surface(mesh, one_verts, one_colors, one_uvs, _material_cull)
	_add_surface(mesh, blend_verts, blend_colors, blend_uvs, _blend_material)
	_add_surface(mesh, oneblend_verts, oneblend_colors, oneblend_uvs, _blend_material_cull)
	if not d_verts.is_empty():
		var tex := ImageTexture.create_from_image(_parent_image(parent_edges))
		var masks := PackedInt32Array(MaterialColors.PATTERN_MASK)
		var format := (Mesh.ARRAY_CUSTOM_RGBA_FLOAT << Mesh.ARRAY_FORMAT_CUSTOM0_SHIFT) | (Mesh.ARRAY_CUSTOM_RGBA_FLOAT << Mesh.ARRAY_FORMAT_CUSTOM1_SHIFT) | (Mesh.ARRAY_CUSTOM_RGBA_FLOAT << Mesh.ARRAY_FORMAT_CUSTOM2_SHIFT)
		# on the parent's plane (project 1), then on its own geometry (0)
		for part in 2:
			var material := ShaderMaterial.new()
			_materials.keep(material, _decal_code, DrawingShading.Kind.DECALS)
			material.set_shader_parameter("parent_tex", tex)
			material.set_shader_parameter("hatch_masks", masks)
			material.set_shader_parameter("project", 1.0 - part)
			var arrays := []
			arrays.resize(Mesh.ARRAY_MAX)
			arrays[Mesh.ARRAY_VERTEX] = d_verts
			arrays[Mesh.ARRAY_COLOR] = d_colors
			arrays[Mesh.ARRAY_TEX_UV] = d_uvs if part == 0 else d_uvs_own
			arrays[Mesh.ARRAY_CUSTOM0] = d_plane
			arrays[Mesh.ARRAY_CUSTOM1] = d_info
			arrays[Mesh.ARRAY_CUSTOM2] = d_own
			mesh.add_surface_from_arrays(Mesh.PRIMITIVE_TRIANGLES, arrays, [], {}, format)
			mesh.surface_set_material(mesh.get_surface_count() - 1, material)
	if not sph_verts.is_empty():
		var arrays := []
		arrays.resize(Mesh.ARRAY_MAX)
		arrays[Mesh.ARRAY_VERTEX] = sph_verts
		arrays[Mesh.ARRAY_COLOR] = sph_colors
		arrays[Mesh.ARRAY_TEX_UV] = sph_uvs
		arrays[Mesh.ARRAY_CUSTOM0] = sph_radius
		mesh.add_surface_from_arrays(Mesh.PRIMITIVE_TRIANGLES, arrays, [], {}, Mesh.ARRAY_CUSTOM_RGB_FLOAT << Mesh.ARRAY_FORMAT_CUSTOM0_SHIFT)
		mesh.surface_set_material(mesh.get_surface_count() - 1, _sphere_material)
	return mesh


## Per parent a row of its edge count, then its edges; each float32 value's
## four bytes fill an RGBA8 texel, which GLES 3 keeps exact.
func _parent_image(parent_edges: Array) -> Image:
	var row_size := (MAX_PARENT_EDGES + 1) * 4
	var rows := maxi(parent_edges.size(), 1)
	var values := PackedFloat32Array()
	values.resize(row_size * rows)
	for row in parent_edges.size():
		var edges: Array = parent_edges[row]
		values[row * row_size] = edges.size()
		for i in mini(edges.size(), MAX_PARENT_EDGES):
			var e: Vector4 = edges[i]
			for c in 4:
				values[row * row_size + (i + 1) * 4 + c] = e[c]
	return Image.create_from_data(row_size, rows, false, Image.FORMAT_RGBA8, values.to_byte_array())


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


## preRender_wheel's points: the near cap's centre, its ring, the tread's far
## ring and the hub ring. The far cap is not drawn.
func _add_wheel_points(shape: StuntsShape, idx: PackedInt32Array, first_near: bool, points: PackedVector3Array) -> void:
	var near := 0 if first_near else 3
	var center := shape.verts[idx[near]]
	var a := shape.verts[idx[near + 1]] - center
	var b := shape.verts[idx[near + 2]] - center
	var to_far := shape.verts[idx[3 - near]] - center
	var outer := _wheel_ring(center, a, b)
	var inner := _wheel_ring(center, a * WHEEL_HUB, b * WHEEL_HUB)
	points.append(to_scene(center))
	for v in outer:
		points.append(to_scene(v))
	for v in outer:
		points.append(to_scene(v + to_far))
	for v in inner:
		points.append(to_scene(v))


## preRender_wheel's quads as corners into a wheel's points: tread, then rim
## and hub, each a rank nearer (_paint_wheels); per-vertex depth.
static func _wheel_quad_corners() -> PackedInt32Array:
	var rim := 1
	var tread := rim + WHEEL_POINTS
	var hub := tread + WHEEL_POINTS
	var corners := PackedInt32Array()
	for i in WHEEL_POINTS:
		var j := (i + 1) % WHEEL_POINTS
		for quad in [[rim + i, rim + j, tread + j, tread + i], [rim + i, rim + j, hub + j, hub + i], [0, hub + i, hub + j, hub + j]]:
			for n in QUAD_CORNERS:
				corners.append(quad[n])
	return corners


## Colours and ranks of the wheels' quads: tread, rim and hub in a wheel's
## material and the next two.
func _paint_wheels(materials: PackedInt32Array, arrays: Array) -> void:
	var colors := PackedColorArray()
	var uvs := PackedVector2Array()
	for material in materials:
		for i in WHEEL_POINTS:
			for part in 3:
				var color := material_color(material + part)
				for n in QUAD_CORNERS.size():
					colors.append(color)
					uvs.append(Vector2(part, 0.0))
	arrays[Mesh.ARRAY_COLOR] = colors
	arrays[Mesh.ARRAY_TEX_UV] = uvs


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
