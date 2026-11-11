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
## A shape drawn in the original's painter's order (the car): each step of that order moves the
## shape this far towards the camera, in world units, so a later primitive always wins.
const ORDER_PUSH := 0.0005
## The original sorts the car with the tile it stands on, so ground and that tile's
## objects lie behind all of it. Here the whole car is moved this far towards the
## camera for the depth test (world units, about 350 shape units, the car's half length and more).
const ORDER_PULL := 3.5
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
var _blend_material := ShaderMaterial.new()
var _car_line_material := ShaderMaterial.new()
var _ordered_material := ShaderMaterial.new()
var _ordered_blend_material := ShaderMaterial.new()


func _init(data: StuntsData) -> void:
	_data = data
	var opaque := Shader.new()
	opaque.code = SHADER_CODE % [str(LAYER_DEPTH_PUSH), str(LAYER_DEPTH_BIAS), H_STRETCH, ""]
	_material.shader = opaque
	var blend := Shader.new()
	blend.code = SHADER_CODE % [str(LAYER_DEPTH_PUSH), str(LAYER_DEPTH_BIAS), H_STRETCH, "\tALPHA = COLOR.a;\n"]
	_blend_material.shader = blend
	var line := Shader.new()
	line.code = LINE_SHADER_CODE.replace("LINE_PUSH", str(LAYER_DEPTH_PUSH)).replace("LINE_BIAS", str(LAYER_DEPTH_BIAS)) % [H_STRETCH, H_STRETCH, H_STRETCH]
	_line_material.shader = line
	# the car's lines are one 320x200 pixel thick (height / 200, 4:3 width / 320), measured on the user's real-game screenshot
	_car_line_material.shader = line
	_car_line_material.set_shader_parameter("line_div", Vector2(240.0, 200.0))
	# a car line is sorted by the average depth of its ends, like a wheel by its cap centre (shape3d.c var_18), so it takes that one depth
	_car_line_material.set_shader_parameter("ordered", 1.0)
	_car_line_material.set_shader_parameter("push", Vector2(ORDER_PUSH, 0.0))
	_car_line_material.set_shader_parameter("pull", ORDER_PULL)
	var ordered := Shader.new()
	var ordered_code := WHEEL_SHADER_CODE.replace("c -= normalize(c) * UV.x * %s;", "c -= normalize(c) * (UV.x * %s + min(" + str(ORDER_PULL) + ", length(c) * 0.6));") % [H_STRETCH, str(ORDER_PUSH), "0.0"]
	ordered.code = ordered_code
	_ordered_material.shader = ordered
	var ordered_blend := Shader.new()
	ordered_blend.code = ordered_code.replace("ALBEDO = COLOR.rgb;", "ALBEDO = COLOR.rgb;\n\tALPHA = COLOR.a;")
	_ordered_blend_material.shader = ordered_blend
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
	mesh.surface_set_material(0, _wheel_material)


## The shape as the original draws it from the current view: only the primitives
## `plan` (ShapeOrder.plan) lists, in its order. Everything lies at the depth of
## the shape's origin, pushed towards the camera by its step in the order, so a
## depth buffer reproduces the painter's order inside the shape while the shape as
## a whole is still placed among the scene by one depth, as the original does.
func build_ordered(mesh: ArrayMesh, shape: StuntsShape, paint: int, plan: Array[Dictionary], backlight := 0x2E) -> void:
	mesh.clear_surfaces()
	var verts := PackedVector3Array()
	var colors := PackedColorArray()
	var uvs := PackedVector2Array()
	var centers := PackedFloat32Array()
	var bverts := PackedVector3Array()
	var bcolors := PackedColorArray()
	var buvs := PackedVector2Array()
	var bcenters := PackedFloat32Array()
	var lverts := PackedVector3Array()
	var lcolors := PackedColorArray()
	var luvs := PackedVector2Array()
	var lothers := PackedFloat32Array()
	for rank in plan.size():
		var prim: Dictionary = shape.prims[plan[rank].prim]
		var materials: PackedByteArray = prim.materials
		var mat := materials[mini(paint, materials.size() - 1)] if materials.size() > 0 else 0
		if mat == 0x2D:
			mat = backlight
		var layer := float(rank * 4)
		if prim.type == StuntsShape.PRIM_WHEEL:
			var wheel_uvs := PackedVector2Array()
			var wheel_centers := PackedFloat32Array()
			_add_wheel(shape, prim.indices, mat, plan[rank].near_first, verts, colors, uvs, wheel_centers)
			# the wheel's own layers 1-3 (tread, ring, hub) go on top of its step; its depth point is the origin
			for n in range(uvs.size() - wheel_centers.size() / 3, uvs.size()):
				uvs[n] = Vector2(layer + uvs[n].x, 0.0)
			for n in wheel_centers.size() / 3:
				centers.append_array([0.0, 0.0, 0.0])
			continue
		var color := material_color(mat)
		if prim.type == StuntsShape.PRIM_LINE:
			var a := _to_godot(shape.verts[prim.indices[0]])
			var b := _to_godot(shape.verts[prim.indices[1]])
			for corner in [[a, b, 1.0], [a, b, -1.0], [b, a, -1.0], [a, b, -1.0], [b, a, 1.0], [b, a, -1.0]]:
				lverts.append(corner[0])
				lcolors.append(color)
				luvs.append(Vector2(layer, corner[2]))
				lothers.append_array([corner[1].x, corner[1].y, corner[1].z])
			continue
		if prim.type < 3 or prim.type > 10:
			continue  # spheres and particles are not built yet
		var blended := false
		if mat < MaterialColors.PATTERN.size() and MaterialColors.PATTERN[mat] == 1:
			color.a = _fill_fraction(MaterialColors.PATTERN_MASK[mat])
			if color.a <= 0.0:
				continue
			blended = true
		var poly := PackedVector3Array()
		for idx in prim.indices:
			poly.append(shape.verts[idx])
		for k in range(1, poly.size() - 1):
			for v in [poly[0], poly[k], poly[k + 1]]:
				if blended:
					bverts.append(_to_godot(v))
					bcolors.append(color)
					buvs.append(Vector2(layer, 0.0))
					bcenters.append_array([0.0, 0.0, 0.0])
				else:
					verts.append(_to_godot(v))
					colors.append(color)
					uvs.append(Vector2(layer, 0.0))
					centers.append_array([0.0, 0.0, 0.0])
	_add_centered_surface(mesh, verts, colors, uvs, centers, _ordered_material)
	_add_centered_surface(mesh, bverts, bcolors, buvs, bcenters, _ordered_blend_material)
	if not lverts.is_empty():
		var arrays := []
		arrays.resize(Mesh.ARRAY_MAX)
		arrays[Mesh.ARRAY_VERTEX] = lverts
		arrays[Mesh.ARRAY_COLOR] = lcolors
		arrays[Mesh.ARRAY_TEX_UV] = luvs
		arrays[Mesh.ARRAY_CUSTOM0] = lothers
		mesh.add_surface_from_arrays(Mesh.PRIMITIVE_TRIANGLES, arrays, [], {}, Mesh.ARRAY_CUSTOM_RGB_FLOAT << Mesh.ARRAY_FORMAT_CUSTOM0_SHIFT)
		mesh.surface_set_material(mesh.get_surface_count() - 1, _car_line_material)


func _add_centered_surface(mesh: ArrayMesh, verts: PackedVector3Array, colors: PackedColorArray, uvs: PackedVector2Array, centers: PackedFloat32Array, material: ShaderMaterial) -> void:
	if verts.is_empty():
		return
	var arrays := []
	arrays.resize(Mesh.ARRAY_MAX)
	arrays[Mesh.ARRAY_VERTEX] = verts
	arrays[Mesh.ARRAY_COLOR] = colors
	arrays[Mesh.ARRAY_TEX_UV] = uvs
	arrays[Mesh.ARRAY_CUSTOM0] = centers
	mesh.add_surface_from_arrays(Mesh.PRIMITIVE_TRIANGLES, arrays, [], {}, Mesh.ARRAY_CUSTOM_RGB_FLOAT << Mesh.ARRAY_FORMAT_CUSTOM0_SHIFT)
	mesh.surface_set_material(mesh.get_surface_count() - 1, material)


func _build(shape: StuntsShape, paint: int, base_layer: int, backlight := 0x2E) -> ArrayMesh:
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
		if mat == 0x2D:
			mat = backlight
		var color := material_color(mat)
		# Dithered materials only fill part of their pixels in the original, so the
		# background shows through; they are drawn blended by their fill fraction.
		var blended := false
		if mat < MaterialColors.PATTERN.size() and MaterialColors.PATTERN[mat] == 1:
			color.a = _fill_fraction(MaterialColors.PATTERN_MASK[mat])
			if color.a <= 0.0:
				continue
			blended = true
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
