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
## The same stretch as a shader expression that follows the projection: it is
## cot(99 units) * (4 / 3) times the camera's half-height in tangents, so it is
## 1.2316 for the 200 row view (fov 65.39) and smaller for the cockpit, whose
## 138 row view has a narrower vertical angle (see `cockpit_frustum`).
const H_STRETCH := "(1.91878 / abs(PROJECTION_MATRIX[1][1]))"


## H_STRETCH for `camera`'s projection: how much wider than the camera's own projection the shaders
## draw everything about the picture's centre (Camera3D.unproject_position does not know it).
static func horizontal_stretch(camera: Camera3D) -> float:
	return 1.91878 / absf(camera.get_camera_projection()[1][1])
## preRender_wheel's constants, 14-bit fractions in the original: the ring point
## coefficients and the hub's size relative to the wheel.
const WHEEL_SIDE := 0x393E / 16384.0
const WHEEL_DIAGONAL := 0x2D41 / 16384.0
const WHEEL_HUB := 0x2500 / 16384.0
## Chocolate Stunts' HyperVision (docs/hypervision.md, hypervision.c) is an analytic visibility
## renderer: submission order does not decide which opaque surface is visible, the nearer one at
## each pixel is, which is what the GPU depth test does, so polygons carry no rank. The exceptions
## are the attached decals (family rule, `DECAL_SHADER_CODE`: 1.0001 nearer, DECAL_RANKS below) and
## the parts of a wheel that share a plane (tread, rim, hub, drawn in that order, one rank apart);
## a rank pulls a primitive towards the camera along its view ray by RANK_EPSILON of its distance,
## four times FLT_EPSILON, the precision of the GPU's depth. Terrain shapes that lie under roads
## start further back (`BACK_SHAPES`), the one place two shapes share a plane.
const RANK_EPSILON := 2.0e-6
const DECAL_RANKS := 50.0
const LAYER_DEPTH_BIAS := RANK_EPSILON
const LAYER_DEPTH_PUSH := 0.0
## Terrain shapes sit under roads and buildings that share their plane (a road on
## a hilltop lies exactly on the hill block), so they are pushed back one layer.
const BACK_SHAPES := ["high", "lake", "lakc", "goup", "gouo", "goui"]

## Dithered materials: the 16 bit mask is two bytes, the high one for even rows and the low one for
## odd rows, and a pixel is painted when bit (7 - (x & 7)) of its row's byte is set. Chocolate Stunts
## (hires_raster.c, `pattern_row`) indexes it with full resolution pixels, the original with 320x200
## ones (draw_patterned_lines, seg012.asm); this follows Chocolate. The unpainted pixels show what is
## behind. COLOR.a carries the material index, the masks are a uniform table (a mask in UV.y lost its low bits to half precision).
const HATCH_CODE := "\tint m = hatch_masks[int(round(COLOR.a * 255.0))];\n\tivec2 p = ivec2(floor(FRAGCOORD.xy));\n\tint b = ((p.y & 1) == 0) ? ((m >> 8) & 255) : (m & 255);\n\tif (((b >> (7 - (p.x & 7))) & 1) == 0) discard;\n"

## Attached decals (z-bias primitives), HyperVision's `family` rule (hypervision.c): where the surface
## already there is the decal's parent (the last primitive without the z-bias flag) the decal wins and
## takes that surface's depth; elsewhere it goes through the ordinary depth test, 1.0001 nearer. Both
## parts are drawn, from the same triangles: `project` 1 moves each vertex along its view ray onto the
## parent's plane (CUSTOM0 = plane normal facing the viewer and distance), which keeps its screen
## position and gives it the parent's depth, and drops the fragment outside the parent's edge planes
## (`parent_tex`: row = count, then one inward plane per edge); `project` 0 leaves the geometry. A decal
## is drawn only while its parent and itself face the camera (CUSTOM1 = parent row, parent two-sided,
## own two-sided; CUSTOM2 = own plane), as `parent_visible` and the polygon test do.
const DECAL_SHADER_CODE := """
shader_type spatial;
render_mode unshaded, cull_disabled;
uniform int hatch_masks[129];
uniform sampler2D parent_tex : filter_nearest;
uniform float project = 1.0;
varying vec3 on_plane;
varying flat float parent_row;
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
}
void fragment() {
	if (project > 0.5) {
		int row = int(round(parent_row));
		int count = int(texelFetch(parent_tex, ivec2(0, row), 0).x);
		for (int i = 0; i < 12; i++) {
			if (i >= count) {
				break;
			}
			vec4 e = texelFetch(parent_tex, ivec2(i + 1, row), 0);
			if (dot(e.xyz, on_plane) + e.w < -0.0002) {
				discard;
			}
		}
	}
	if (COLOR.a < 0.9) {
		int m = hatch_masks[int(round(COLOR.a * 255.0))];
		ivec2 p = ivec2(floor(FRAGCOORD.xy));
		int b = ((p.y & 1) == 0) ? ((m >> 8) & 255) : (m & 255);
		if (((b >> (7 - (p.x & 7))) & 1) == 0) {
			discard;
		}
	}
	ALBEDO = COLOR.rgb;
}
"""

const SHADER_CODE := """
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

## Lines (the original's primitive type 2) are 1/864 of the view height thick,
## measured along the line's minor axis as a line rasteriser draws them. The width
## comes from the user's real-game screenshots (2 pixels at 1728 high, on near and
## far signs alike), not from the source. Each is a quad widened in screen space;
## UV.x is the depth layer, UV.y the side, CUSTOM0 the other end of the line.
const LINE_SHADER_CODE := """
shader_type spatial;
render_mode unshaded, cull_disabled;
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
}
void fragment() {
	ALBEDO = COLOR.rgb;
}
"""

## Spheres (primitive type 11) are a filled disc whose screen radius is the distance between the
## primitive's two vertices projected at the first one's depth (`_primtype_sphere`, shape3d.c;
## hires_draw_sphere builds the perimeter at the centre's inverse depth): a camera-facing disc of that
## world radius at the centre's depth. UV is the corner (-1..1), CUSTOM0 = (radius, rank).
const SPHERE_SHADER_CODE := """
shader_type spatial;
render_mode unshaded, cull_disabled;
void vertex() {
	vec3 c = (MODELVIEW_MATRIX * vec4(VERTEX, 1.0)).xyz;
	c.xy += UV * CUSTOM0.x;
	c *= 1.0 - CUSTOM0.y * %s;
	POSITION = PROJECTION_MATRIX * vec4(c, 1.0);
	POSITION.x *= %s;
}
void fragment() {
	if (dot(UV, UV) > 1.0) discard;
	ALBEDO = COLOR.rgb;
}
"""

var _data: StuntsData
var _cache := {}
## Plugins' colours of the materials past the original's list (CarPaint.add_colors): material -> Color.
## Empty without plugins: every material then the palette's colour, as before.
static var plugin_colors := {}
static var _shaders := {}  # _shader's, by code
var _line_material := ShaderMaterial.new()
var _material := ShaderMaterial.new()
var _decal_shader: Shader
var _blend_material := ShaderMaterial.new()
var _sphere_material := ShaderMaterial.new()
var _material_cull := ShaderMaterial.new()
var _blend_material_cull := ShaderMaterial.new()
var _car_line_material := ShaderMaterial.new()


func _init(data: StuntsData) -> void:
	_data = data
	var opaque := _shader(SHADER_CODE % [str(LAYER_DEPTH_PUSH), str(LAYER_DEPTH_BIAS), H_STRETCH, ""])
	_material.shader = opaque
	var blend := _shader(SHADER_CODE % [str(LAYER_DEPTH_PUSH), str(LAYER_DEPTH_BIAS), H_STRETCH, HATCH_CODE])
	_blend_material.shader = blend
	# one-sided polygons: transformed_shape_op skips a primitive whose projected
	# points are not facing the camera unless flag 1 (two-sided) is set
	var opaque_cull := _shader(opaque.code.replace("cull_disabled", "cull_back"))
	_material_cull.shader = opaque_cull
	var blend_cull := _shader(blend.code.replace("cull_disabled", "cull_back"))
	_blend_material_cull.shader = blend_cull
	var masks := PackedInt32Array(MaterialColors.PATTERN_MASK)
	_blend_material.set_shader_parameter("hatch_masks", masks)
	_blend_material_cull.set_shader_parameter("hatch_masks", masks)
	var line := _shader(LINE_SHADER_CODE.replace("LINE_BIAS", str(LAYER_DEPTH_BIAS)) % [H_STRETCH, H_STRETCH, H_STRETCH])
	_line_material.shader = line
	# the car's lines are one 320x200 pixel thick (height / 200, 4:3 width / 320), measured on the user's real-game screenshot
	_car_line_material.shader = line
	_car_line_material.set_shader_parameter("line_div", Vector2(240.0, 200.0))
	_decal_shader = _shader(DECAL_SHADER_CODE % [str(LAYER_DEPTH_BIAS), H_STRETCH])
	var sphere := _shader(SPHERE_SHADER_CODE % [str(LAYER_DEPTH_BIAS), H_STRETCH])
	_sphere_material.shader = sphere


## One Shader per code for every ShapeMesh, so a new race does not compile them again.
static func _shader(code: String) -> Shader:
	if not _shaders.has(code):
		var shader := Shader.new()
		shader.code = code
		_shaders[code] = shader
	return _shaders[code]


## Mesh for a shape with the given paint job index, or null if it has no polygons.
func get_mesh(shape_name: String, paint: int) -> ArrayMesh:
	var key := "%s/%d" % [shape_name, paint]
	if _cache.has(key):
		return _cache[key]
	var shape: StuntsShape = _data.shapes.get(shape_name)
	var mesh: ArrayMesh = null
	if shape != null:
		mesh = _build(shape, paint, -2.0 * DECAL_RANKS if shape_name in BACK_SHAPES else 0.0)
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
	var mesh := build_lines(_data.shapes[shape_name], paint, mask)
	_cache[key] = mesh
	return mesh


## Every line of a shape (mask -1) or those with one view sector mask, not cached:
## the car's lines follow its moving wheel vertices (suspension arms, axles).
func build_lines(shape: StuntsShape, paint: int, mask := -1) -> ArrayMesh:
	var verts := PackedVector3Array()
	var colors := PackedColorArray()
	var uvs := PackedVector2Array()
	var others := PackedFloat32Array()
	for prim_index in shape.prims.size():
		var prim: Dictionary = shape.prims[prim_index]
		if prim.type != StuntsShape.PRIM_LINE or (mask >= 0 and prim.cull1 != mask):
			continue
		var rank := DECAL_RANKS if prim.flags & StuntsShape.PRIM_FLAG_ZBIAS else 0.0
		var materials: PackedByteArray = prim.materials
		var color := material_color(materials[mini(paint, materials.size() - 1)])
		var a := _to_godot(shape.verts[prim.indices[0]])
		var b := _to_godot(shape.verts[prim.indices[1]])
		# two triangles; the far end's side is negated because its direction is reversed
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
	mesh.surface_set_material(0, _car_line_material if mask < 0 else _line_material)
	return mesh


## The plane of a polygon (Godot object space) with its normal towards the side it is drawn from: Godot
## draws clockwise triangles, so that is against the Newell normal. Returns (normal, distance).
func _plane_facing_viewer(poly: PackedVector3Array) -> Vector4:
	var n := -_poly_normal(poly)
	return Vector4(n.x, n.y, n.z, n.dot(poly[0]))


## One plane per edge of a polygon, positive inside: (normal, offset) with normal . p + offset >= 0.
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


## Palette color of a shape material; materials map through the game's color list. A material past
## the list that a plugin gave a colour (CarPaint.add_color) is drawn in that colour.
func material_color(material: int) -> Color:
	if material >= MaterialColors.PALETTE_INDEX.size() and plugin_colors.has(material):
		return plugin_colors[material]
	var index: int = MaterialColors.PALETTE_INDEX[material] if material < MaterialColors.PALETTE_INDEX.size() else material
	return _data.palette[index & 0xFF]


## Mesh for a car body: its shape without the wheels, which move while driving.
## Material 0x2D is the brake lights; frame.c draws it as 0x2F while the car
## brakes and 0x2E otherwise (backlights_paint_override).
func build(shape: StuntsShape, paint: int, braking := false) -> ArrayMesh:
	return _build(shape, paint, 0, 0x2F if braking else 0x2E)


## The same with the brake lights in material `backlight` (run_car_menu sets backlights_paint_override
## to 0x2D, the shape's own material).
func build_with_backlight(shape: StuntsShape, paint: int, backlight: int) -> ArrayMesh:
	return _build(shape, paint, 0, backlight)


## The car lines' thickness: viewport height / div.y rows and (height / width) / div.x across (for a
## picture that is not the whole 200-row screen; the race keeps 240 x 200).
func set_car_line_div(div: Vector2) -> void:
	_car_line_material.set_shader_parameter("line_div", div)


## is_facing_camera for each wheel primitive, as a bit mask: a set bit means the
## first cap is the nearer one. It looks at the cap's projected center and radii.
func wheel_facing(shape: StuntsShape, car: Transform3D, camera: Camera3D) -> int:
	var mask := 0
	var wheel := 0
	for prim in shape.prims:
		if prim.type != StuntsShape.PRIM_WHEEL:
			continue
		var points: Array[Vector2] = []
		for k in 3:
			points.append(camera.unproject_position(car * _to_godot(shape.verts[prim.indices[k]])))
		var d0 := points[0] - points[1]
		var d1 := points[2] - points[1]
		if d1.x * d0.y - d0.x * d1.y > 0.0:
			mask |= 1 << wheel
		wheel += 1
	return mask


## Replaces the contents of `mesh` with the shape's wheels as they are now.
func update_wheels(mesh: ArrayMesh, shape: StuntsShape, paint: int, facing: int) -> void:
	var verts := PackedVector3Array()
	var colors := PackedColorArray()
	var uvs := PackedVector2Array()
	var wheel := 0
	for prim_index in shape.prims.size():
		var prim: Dictionary = shape.prims[prim_index]
		if prim.type != StuntsShape.PRIM_WHEEL:
			continue
		var materials: PackedByteArray = prim.materials
		_add_wheel(shape, prim.indices, materials[mini(paint, materials.size() - 1)], (facing >> wheel) & 1 == 1, verts, colors, uvs, 0.0)
		wheel += 1
	mesh.clear_surfaces()
	if verts.is_empty():
		return
	var arrays := []
	arrays.resize(Mesh.ARRAY_MAX)
	arrays[Mesh.ARRAY_VERTEX] = verts
	arrays[Mesh.ARRAY_COLOR] = colors
	arrays[Mesh.ARRAY_TEX_UV] = uvs
	mesh.add_surface_from_arrays(Mesh.PRIMITIVE_TRIANGLES, arrays)
	# hires_draw_wheel: per-vertex depth, tread then rim then hub, the later one winning a tie
	mesh.surface_set_material(0, _material)


func _build(shape: StuntsShape, paint: int, base_layer: float, backlight := 0x2E) -> ArrayMesh:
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
	var parent := PackedVector3Array()  # the last primitive without the z-bias flag, in Godot object space
	var parent_valid := false  # it is a drawn polygon
	var parent_two_sided := 0.0
	var parent_rows := 0
	var parent_edges: Array = []  # per parent row: Array of Vector4 inward edge planes
	var parent_row := -1
	var d_verts := PackedVector3Array()
	var d_colors := PackedColorArray()
	var d_uvs := PackedVector2Array()  # rank of the part on the parent's plane
	var d_uvs_own := PackedVector2Array()  # rank of the part on the decal's own geometry, DECAL_RANKS nearer
	var d_plane := PackedFloat32Array()
	var d_own := PackedFloat32Array()
	var d_info := PackedFloat32Array()
	for prim_index in shape.prims.size():
		var prim: Dictionary = shape.prims[prim_index]
		var indices: PackedInt32Array = prim.indices
		var materials: PackedByteArray = prim.materials
		var mat := materials[mini(paint, materials.size() - 1)] if materials.size() > 0 else 0
		if mat == 0x2D:
			mat = backlight
		var color := material_color(mat)
		# Dithered materials only fill part of their pixels in the original, so the
		# background shows through; they are drawn blended by their fill fraction.
		var blended := false
		var mask := 0
		var attached: bool = (prim.flags & StuntsShape.PRIM_FLAG_ZBIAS) != 0
		if mat < MaterialColors.PATTERN.size() and MaterialColors.PATTERN[mat] == 1:
			mask = MaterialColors.PATTERN_MASK[mat]
			if mask == 0:
				if not attached:
					parent_valid = false
				continue
			blended = true
			color.a = mat / 255.0
		if not attached and not (prim.type >= 3 and prim.type <= 10):
			parent_valid = false  # the family of a line, sphere or wheel has no polygon pixels for a decal
		if prim.type == StuntsShape.PRIM_SPHERE:
			var c := _to_godot(shape.verts[indices[0]])
			var rad := (shape.verts[indices[0]] - shape.verts[indices[1]]).length() * SCALE
			for corner in [Vector2(-1, -1), Vector2(1, -1), Vector2(1, 1), Vector2(-1, -1), Vector2(1, 1), Vector2(-1, 1)]:
				sph_verts.append(c)
				sph_colors.append(color)
				sph_uvs.append(corner)
				sph_radius.append_array([rad, base_layer + (DECAL_RANKS if attached else 0.0), 0.0])
			continue
		if prim.type < 3 or prim.type > 10:
			continue
		var layer := Vector2(base_layer + (0.0 if not attached else parent_layer + 1.0 + decals_of_parent), 0.0)
		var poly := PackedVector3Array()
		for idx in indices:
			poly.append(_to_godot(shape.verts[idx]))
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
			# the family before it is no drawn polygon (a line, sphere, wheel or an empty dither): the decal
			# is drawn through the ordinary depth test, 1.0001 nearer
			layer.x = base_layer + DECAL_RANKS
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
		var tex_image := Image.create(13, maxi(parent_edges.size(), 1), false, Image.FORMAT_RGBAF)
		for row in parent_edges.size():
			var edges: Array = parent_edges[row]
			tex_image.set_pixel(0, row, Color(edges.size(), 0, 0, 0))
			for i in mini(edges.size(), 12):
				var e: Vector4 = edges[i]
				tex_image.set_pixel(i + 1, row, Color(e.x, e.y, e.z, e.w))
		var tex := ImageTexture.create_from_image(tex_image)
		var masks := PackedInt32Array(MaterialColors.PATTERN_MASK)
		var format := (Mesh.ARRAY_CUSTOM_RGBA_FLOAT << Mesh.ARRAY_FORMAT_CUSTOM0_SHIFT) | (Mesh.ARRAY_CUSTOM_RGBA_FLOAT << Mesh.ARRAY_FORMAT_CUSTOM1_SHIFT) | (Mesh.ARRAY_CUSTOM_RGBA_FLOAT << Mesh.ARRAY_FORMAT_CUSTOM2_SHIFT)
		# the part on the parent's plane (project 1) and the part on the decal's own geometry (project 0)
		for part in 2:
			var material := ShaderMaterial.new()
			material.shader = _decal_shader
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


## A wheel primitive holds two cap centers, each followed by two radius points.
## preRender_wheel paints in order: the tread in the material's color, then on the
## nearer cap a ring in the next color and the hub in the one after. The far cap is
## not drawn. All of it goes in at the depth of the nearer cap's center, as the
## original sorts a wheel by that one point, so the parts can only cover each other
## in painting order.
func _add_wheel(shape: StuntsShape, idx: PackedInt32Array, material: int, first_near: bool, verts: PackedVector3Array, colors: PackedColorArray, uvs: PackedVector2Array, rank: float) -> void:
	const POINTS := 16
	var near := 0 if first_near else 3
	var center := shape.verts[idx[near]]
	var a := shape.verts[idx[near + 1]] - center
	var b := shape.verts[idx[near + 2]] - center
	var to_far := shape.verts[idx[3 - near]] - center
	var outer := _wheel_ring(center, a, b)
	var inner := _wheel_ring(center, a * WHEEL_HUB, b * WHEEL_HUB)
	var quads := []
	for i in POINTS:
		var j := (i + 1) % POINTS
		quads.append([[outer[i], outer[j], outer[j] + to_far, outer[i] + to_far], material, rank])
		quads.append([[outer[i], outer[j], inner[j], inner[i]], material + 1, rank + 1.0])
		quads.append([[center, inner[i], inner[j], inner[j]], material + 2, rank + 2.0])
	for quad in quads:
		var color := material_color(quad[1])
		for n in [0, 1, 2, 0, 2, 3]:
			verts.append(_to_godot(quad[0][n]))
			colors.append(color)
			uvs.append(Vector2(quad[2], 0.0))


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
