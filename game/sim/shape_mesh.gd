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
const WHEEL_LAYER_PUSH := 0.0004
const WHEEL_LAYER_BIAS := 0.0000015
## A shape drawn in the original's painter's order (the car): each step of that order moves the
## shape this far towards the camera, in world units, so a later primitive always wins.
const ORDER_PUSH := 0.0005
## The original sorts the car with the tile it stands on, so ground and that tile's
## objects lie behind all of it. Here the whole car is moved this far towards the
## camera for the depth test (world units, about 350 shape units, the car's half length and more).
const ORDER_PULL := 3.5
## Terrain shapes sit under roads and buildings that share their plane (a road on
## a hilltop lies exactly on the hill block), so they are pushed back one layer.
const BACK_SHAPES := ["high", "lake", "lakc", "goup", "gouo", "goui"]

## Dithered materials: the 16 bit mask is two bytes, the high one for even rows and the low one for
## odd rows, and a pixel is painted when bit (7 - (x & 7)) of its row's byte is set. Chocolate Stunts
## (hires_raster.c, `pattern_row`) indexes it with full resolution pixels, the original with 320x200
## ones (draw_patterned_lines, seg012.asm); this follows Chocolate. The unpainted pixels show what is
## behind. COLOR.a carries the material index, the masks are a uniform table (a mask in UV.y lost its low bits to half precision).
const HATCH_CODE := "\tint m = hatch_masks[int(round(COLOR.a * 255.0))];\n\tivec2 p = ivec2(floor(FRAGCOORD.xy));\n\tint b = ((p.y & 1) == 0) ? ((m >> 8) & 255) : (m & 255);\n\tif (((b >> (7 - (p.x & 7))) & 1) == 0) discard;\n"

## Attached decals (z-bias primitives), HyperVision's `family` rule: drawn only where their parent (the
## last primitive without the z-bias flag) is, at the parent's depth, and only while the parent is
## drawn. Each decal vertex is moved along its view ray onto the parent's plane (CUSTOM0 = plane
## normal facing the viewer and distance, CUSTOM1 = parent row, parent two-sided flag), which keeps its
## screen position and gives it the parent's depth; the fragment is dropped outside the parent's edge
## planes (`parent_tex`: row = count, then one inward plane per edge). `DECAL_PUSH` per rank only
## lets the later decal of a parent win a tie, as ties go to the later primitive in hypervision.c.
const DECAL_PUSH := 0.0003
const DECAL_BIAS := 0.000002
const DECAL_SHADER_CODE := """
shader_type spatial;
render_mode unshaded, cull_disabled;
uniform int hatch_masks[129];
uniform sampler2D parent_tex : filter_nearest;
varying vec3 on_plane;
varying flat float parent_row;
void vertex() {
	vec3 cam = (inverse(MODEL_MATRIX) * vec4(INV_VIEW_MATRIX[3].xyz, 1.0)).xyz;
	vec3 pn = CUSTOM0.xyz;
	float pd = CUSTOM0.w;
	bool front = dot(pn, cam) - pd > 0.0 || CUSTOM1.y > 0.5;
	vec3 dir = VERTEX - cam;
	float den = dot(pn, dir);
	vec3 v = VERTEX;
	if (abs(den) > 1e-9) {
		v = cam + dir * ((pd - dot(pn, cam)) / den);
	}
	on_plane = v;
	parent_row = CUSTOM1.x;
	vec3 w = (MODELVIEW_MATRIX * vec4(v, 1.0)).xyz;
	w -= normalize(w) * UV.x * %s;
	w *= 1.0 - UV.x * %s;
	POSITION = PROJECTION_MATRIX * vec4(w, 1.0);
	POSITION.x *= %s;
	if (!front) {
		POSITION = vec4(2.0, 2.0, 2.0, 1.0);
	}
}
void fragment() {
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
uniform float mid_depth = 0.0;
uniform float ordered = 0.0;
uniform vec2 push = vec2(LINE_PUSH, LINE_BIAS);
uniform float pull = 0.0;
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
	vec3 d = mix(a, (a + b) * 0.5, mid_depth);
	d = mix(d, (MODELVIEW_MATRIX * vec4(0.0, 0.0, 0.0, 1.0)).xyz, ordered);
	d -= normalize(d) * (UV.x * push.x + min(pull, length(d) * 0.6));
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

## Spheres (primitive type 11) are a filled disc whose screen radius is the distance
## between the primitive's two vertices projected at the first one's depth
## (`_primtype_sphere`, shape3d.c): a camera-facing disc of that world radius. UV is the
## corner (-1..1), CUSTOM0.x the radius. The depth is the centre pulled towards the
## camera by the radius so it wins over the surface it sits on.
const SPHERE_SHADER_CODE := """
shader_type spatial;
render_mode unshaded, cull_disabled;
void vertex() {
	vec3 c = (MODELVIEW_MATRIX * vec4(VERTEX, 1.0)).xyz;
	float r = CUSTOM0.x;
	c.xy += UV * r;
	c.z += r;
	POSITION = PROJECTION_MATRIX * vec4(c, 1.0);
	POSITION.x *= %s;
}
void fragment() {
	if (dot(UV, UV) > 1.0) discard;
	ALBEDO = COLOR.rgb;
}
"""

## Wheels are placed on screen normally but take their depth from one point
## (CUSTOM0, the nearer cap's center), layered by UV.x in painting order.
const WHEEL_SHADER_CODE := """
shader_type spatial;
render_mode unshaded, cull_disabled;
void vertex() {
	POSITION = PROJECTION_MATRIX * MODELVIEW_MATRIX * vec4(VERTEX, 1.0);
	POSITION.x *= %s;
	vec3 c = (MODELVIEW_MATRIX * vec4(CUSTOM0.xyz, 1.0)).xyz;
	c -= normalize(c) * UV.x * %s;
	c *= 1.0 - UV.x * %s;
	vec4 depth = PROJECTION_MATRIX * vec4(c, 1.0);
	POSITION.z = depth.z / depth.w * POSITION.w;
}
void fragment() {
	ALBEDO = COLOR.rgb;
}
"""

var _data: StuntsData
var _cache := {}
var _line_material := ShaderMaterial.new()
var _wheel_material := ShaderMaterial.new()
var _material := ShaderMaterial.new()
var _decal_shader := Shader.new()
var _wheel_depth_material := ShaderMaterial.new()
var _blend_material := ShaderMaterial.new()
var _sphere_material := ShaderMaterial.new()
var _material_cull := ShaderMaterial.new()
var _blend_material_cull := ShaderMaterial.new()
var _car_line_material := ShaderMaterial.new()


func _init(data: StuntsData) -> void:
	_data = data
	var opaque := Shader.new()
	opaque.code = SHADER_CODE % [str(LAYER_DEPTH_PUSH), str(LAYER_DEPTH_BIAS), H_STRETCH, ""]
	_material.shader = opaque
	var blend := Shader.new()
	blend.code = SHADER_CODE % [str(LAYER_DEPTH_PUSH), str(LAYER_DEPTH_BIAS), H_STRETCH, HATCH_CODE]
	_blend_material.shader = blend
	# one-sided polygons: transformed_shape_op skips a primitive whose projected
	# points are not facing the camera unless flag 1 (two-sided) is set
	var opaque_cull := Shader.new()
	opaque_cull.code = opaque.code.replace("cull_disabled", "cull_back")
	_material_cull.shader = opaque_cull
	var blend_cull := Shader.new()
	blend_cull.code = blend.code.replace("cull_disabled", "cull_back")
	_blend_material_cull.shader = blend_cull
	var masks := PackedInt32Array(MaterialColors.PATTERN_MASK)
	_blend_material.set_shader_parameter("hatch_masks", masks)
	_blend_material_cull.set_shader_parameter("hatch_masks", masks)
	var line := Shader.new()
	line.code = LINE_SHADER_CODE.replace("LINE_PUSH", str(LAYER_DEPTH_PUSH)).replace("LINE_BIAS", str(LAYER_DEPTH_BIAS)) % [H_STRETCH, H_STRETCH, H_STRETCH]
	_line_material.shader = line
	# the car's lines are one 320x200 pixel thick (height / 200, 4:3 width / 320), measured on the user's real-game screenshot
	_car_line_material.shader = line
	_car_line_material.set_shader_parameter("line_div", Vector2(240.0, 200.0))
	# a car line keeps its own per-pixel depth, as Chocolate Stunts' HyperVision draws it; the earlier
	# shape-origin depth pulled towards the camera drew far-side lines over the hood (Tesla)
	# wheels: the layers only keep rim and hub over the tread, so their push is tiny (the body's 0.03 per layer
	# pulled a tire up to 9 shape units through the nose of a thin car such as JAGU)
	var wheel_depth := Shader.new()
	wheel_depth.code = SHADER_CODE % [str(WHEEL_LAYER_PUSH), str(WHEEL_LAYER_BIAS), H_STRETCH, ""]
	_wheel_depth_material.shader = wheel_depth
	_decal_shader.code = DECAL_SHADER_CODE % [str(DECAL_PUSH), str(DECAL_BIAS), H_STRETCH]
	var sphere := Shader.new()
	sphere.code = SPHERE_SHADER_CODE % [H_STRETCH]
	_sphere_material.shader = sphere
	var wheel := Shader.new()
	wheel.code = WHEEL_SHADER_CODE % [H_STRETCH, str(LAYER_DEPTH_PUSH), str(LAYER_DEPTH_BIAS)]
	_wheel_material.shader = wheel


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
	var mesh := build_lines(_data.shapes[shape_name], paint, mask)
	_cache[key] = mesh
	return mesh


## Every line of a shape (mask -1) or those with one view sector mask, not cached:
## the car's lines follow its moving wheel vertices (suspension arms, axles).
func build_lines(shape: StuntsShape, paint: int, mask := -1) -> ArrayMesh:
	var top_layer := 1
	for layer in Coplanar.analyze(shape).layers:
		top_layer = maxi(top_layer, layer)
	var verts := PackedVector3Array()
	var colors := PackedColorArray()
	var uvs := PackedVector2Array()
	var others := PackedFloat32Array()
	for prim in shape.prims:
		if prim.type != StuntsShape.PRIM_LINE or (mask >= 0 and prim.cull1 != mask):
			continue
		var materials: PackedByteArray = prim.materials
		var color := material_color(materials[mini(paint, materials.size() - 1)])
		var a := _to_godot(shape.verts[prim.indices[0]])
		var b := _to_godot(shape.verts[prim.indices[1]])
		# two triangles; the far end's side is negated because its direction is reversed
		for corner in [[a, b, 1.0], [a, b, -1.0], [b, a, -1.0], [a, b, -1.0], [b, a, 1.0], [b, a, -1.0]]:
			verts.append(corner[0])
			colors.append(color)
			uvs.append(Vector2(top_layer + 1 if mask >= 0 else 1, corner[2]))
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


## Palette color of a shape material; materials map through the game's color list.
func material_color(material: int) -> Color:
	var index: int = MaterialColors.PALETTE_INDEX[material] if material < MaterialColors.PALETTE_INDEX.size() else material
	return _data.palette[index & 0xFF]


## Mesh for a car body: its shape without the wheels, which move while driving.
## Material 0x2D is the brake lights; frame.c draws it as 0x2F while the car
## brakes and 0x2E otherwise (backlights_paint_override).
func build(shape: StuntsShape, paint: int, braking := false) -> ArrayMesh:
	return _build(shape, paint, 0, 0x2F if braking else 0x2E)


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
	var centers := PackedFloat32Array()
	var wheel := 0
	for prim in shape.prims:
		if prim.type != StuntsShape.PRIM_WHEEL:
			continue
		var materials: PackedByteArray = prim.materials
		_add_wheel(shape, prim.indices, materials[mini(paint, materials.size() - 1)], (facing >> wheel) & 1 == 1, verts, colors, uvs, centers)
		wheel += 1
	mesh.clear_surfaces()
	if verts.is_empty():
		return
	var arrays := []
	arrays.resize(Mesh.ARRAY_MAX)
	arrays[Mesh.ARRAY_VERTEX] = verts
	arrays[Mesh.ARRAY_COLOR] = colors
	arrays[Mesh.ARRAY_TEX_UV] = uvs
	arrays[Mesh.ARRAY_CUSTOM0] = centers
	mesh.add_surface_from_arrays(Mesh.PRIMITIVE_TRIANGLES, arrays, [], {}, Mesh.ARRAY_CUSTOM_RGB_FLOAT << Mesh.ARRAY_FORMAT_CUSTOM0_SHIFT)
	# real per-pixel depth like HyperVision (hires_draw_wheel); the layers keep rim and hub over the tread
	mesh.surface_set_material(0, _wheel_depth_material)


func _build(shape: StuntsShape, paint: int, base_layer: int, backlight := 0x2E) -> ArrayMesh:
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
	var layers: PackedInt32Array = Coplanar.analyze(shape).layers
	var parent := PackedVector3Array()  # the last primitive without the z-bias flag, in Godot object space
	var parent_valid := false  # it is a drawn polygon
	var parent_two_sided := 0.0
	var parent_rows := 0
	var parent_edges: Array = []  # per parent row: Array of Vector4 inward edge planes
	var parent_row := -1
	var decal_rank := 0
	var d_verts := PackedVector3Array()
	var d_colors := PackedColorArray()
	var d_uvs := PackedVector2Array()
	var d_plane := PackedFloat32Array()
	var d_info := PackedFloat32Array()
	for prim_index in shape.prims.size():
		var prim: Dictionary = shape.prims[prim_index]
		var indices: PackedByteArray = prim.indices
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
				sph_radius.append_array([rad, 0.0, 0.0])
			continue
		if prim.type < 3 or prim.type > 10:
			continue
		var layer := Vector2(base_layer + (layers[prim_index] if not attached else 0), 0.0)
		var poly := PackedVector3Array()
		for idx in indices:
			poly.append(_to_godot(shape.verts[idx]))
		if attached:
			if not parent_valid:
				continue
			decal_rank += 1
			var plane := _plane_facing_viewer(parent)
			for k in range(1, poly.size() - 1):
				for v in [poly[0], poly[k], poly[k + 1]]:
					d_verts.append(v)
					d_colors.append(color)
					d_uvs.append(Vector2(decal_rank, 0.0))
					d_plane.append_array([plane.x, plane.y, plane.z, plane.w])
					d_info.append_array([float(parent_row), parent_two_sided, 0.0, 0.0])
			continue
		parent = poly
		parent_valid = true
		parent_two_sided = 1.0 if (prim.flags & StuntsShape.PRIM_FLAG_TWOSIDED) != 0 else 0.0
		parent_edges.append(_inward_edges(poly))
		parent_row = parent_edges.size() - 1
		decal_rank = 0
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
		var material := ShaderMaterial.new()
		material.shader = _decal_shader
		material.set_shader_parameter("parent_tex", ImageTexture.create_from_image(tex_image))
		material.set_shader_parameter("hatch_masks", PackedInt32Array(MaterialColors.PATTERN_MASK))
		var arrays := []
		arrays.resize(Mesh.ARRAY_MAX)
		arrays[Mesh.ARRAY_VERTEX] = d_verts
		arrays[Mesh.ARRAY_COLOR] = d_colors
		arrays[Mesh.ARRAY_TEX_UV] = d_uvs
		arrays[Mesh.ARRAY_CUSTOM0] = d_plane
		arrays[Mesh.ARRAY_CUSTOM1] = d_info
		mesh.add_surface_from_arrays(Mesh.PRIMITIVE_TRIANGLES, arrays, [], {}, (Mesh.ARRAY_CUSTOM_RGBA_FLOAT << Mesh.ARRAY_FORMAT_CUSTOM0_SHIFT) | (Mesh.ARRAY_CUSTOM_RGBA_FLOAT << Mesh.ARRAY_FORMAT_CUSTOM1_SHIFT))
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


## Fraction of the pixels a 4x4 dither mask paints.
func _fill_fraction(mask: int) -> float:
	var bits := 0
	for i in 16:
		bits += (mask >> i) & 1
	return bits / 16.0


## A wheel primitive holds two cap centers, each followed by two radius points.
## preRender_wheel paints in order: the tread in the material's color, then on the
## nearer cap a ring in the next color and the hub in the one after. The far cap is
## not drawn. All of it goes in at the depth of the nearer cap's center, as the
## original sorts a wheel by that one point, so the parts can only cover each other
## in painting order.
func _add_wheel(shape: StuntsShape, idx: PackedByteArray, material: int, first_near: bool, verts: PackedVector3Array, colors: PackedColorArray, uvs: PackedVector2Array, centers: PackedFloat32Array) -> void:
	const POINTS := 16
	var near := 0 if first_near else 3
	var center := shape.verts[idx[near]]
	var a := shape.verts[idx[near + 1]] - center
	var b := shape.verts[idx[near + 2]] - center
	var to_far := shape.verts[idx[3 - near]] - center
	var outer := _wheel_ring(center, a, b)
	var inner := _wheel_ring(center, a * WHEEL_HUB, b * WHEEL_HUB)
	var depth_point := _to_godot(center)
	var quads := []
	for i in POINTS:
		var j := (i + 1) % POINTS
		quads.append([[outer[i], outer[j], outer[j] + to_far, outer[i] + to_far], material, 1.0])
		quads.append([[outer[i], outer[j], inner[j], inner[i]], material + 1, 2.0])
		quads.append([[center, inner[i], inner[j], inner[j]], material + 2, 3.0])
	for quad in quads:
		var color := material_color(quad[1])
		for n in [0, 1, 2, 0, 2, 3]:
			verts.append(_to_godot(quad[0][n]))
			colors.append(color)
			uvs.append(Vector2(quad[2], 0.0))
			centers.append_array([depth_point.x, depth_point.y, depth_point.z])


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
