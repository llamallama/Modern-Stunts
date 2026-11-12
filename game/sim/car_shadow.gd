class_name CarShadow
extends RefCounted
## The car's shadow as Chocolate Stunts (HyperVision, shape3d_hires_shadow*.c) draws it: the
## plan view of every polygon, wheel (an ellipse extruded between its two caps) and sphere of
## the car shape, filled into a 128 x 256 mask, laid on the ground plane under the car in
## black at 96/255 opacity, moved along the horizontal sun direction by
## min((gap + height * 0.6) * cotangent, 0.7 * min(half width, half length)). The sun shines
## towards +Z (north) at cotangent 0.36397 (HIRES_CAR_SHADOW_SUN_COTANGENT), gap is the 6 units
## between the car shape's origin and its contact plane.
## DEVIATION: Chocolate casts it onto the receiving surfaces by ray tests per pixel and
## fades it with the car's height; here it is one quad in the car's own ground plane
## (y = -6 in shape units), so on a hill or in the air it follows the car.

const WIDTH := 128
const LENGTH := 256
const BORDER := 2
const SUN_COTANGENT := 0.363970
const HEIGHT_SCALE := 0.6
const OFFSET_LIMIT_SCALE := 0.7
const MAX_OPACITY := 96.0 / 255.0
const GAP := 6.0
const GROUND := -6.0
const ROUND_POINTS := 12
const LIFT := 0.05
## Towards the camera, in world units, so the shadow beats the road it lies on.
const PUSH := 0.003

const SHADER_CODE := """
shader_type spatial;
render_mode unshaded, cull_disabled, depth_draw_never;
uniform sampler2D mask : filter_linear, repeat_disable;
uniform vec4 bounds;
uniform vec2 offset;
uniform float opacity = 0.376;
varying vec2 lp;
void vertex() {
	lp = VERTEX.xz;
	vec3 v = (MODELVIEW_MATRIX * vec4(VERTEX, 1.0)).xyz;
	v -= normalize(v) * %s;
	POSITION = PROJECTION_MATRIX * vec4(v, 1.0);
	POSITION.x *= %s;
}
void fragment() {
	vec2 s = vec2(lp.x, -lp.y) / 0.01 - offset;
	vec2 uv = (s - bounds.xy) / (bounds.zw - bounds.xy);
	if (uv.x < 0.0 || uv.y < 0.0 || uv.x > 1.0 || uv.y > 1.0) discard;
	float c = texture(mask, uv).r;
	if (c <= 0.0) discard;
	ALBEDO = vec3(0.0);
	ALPHA = opacity * c;
}
"""

var min_x := 1e9
var max_x := -1e9
var min_z := 1e9
var max_z := -1e9
var height := 0.0
var node: MeshInstance3D
var _material := ShaderMaterial.new()
var _image: Image
var _ground_offset := 0  # CarGround.offset: the car is drawn that far below its origin, the contact plane with it


## The shadow for a car shape (vertices as they are when the car stands still).
static func create(shape: StuntsShape, ground_offset := 0) -> CarShadow:
	var s := CarShadow.new()
	s._ground_offset = ground_offset
	s._build(shape)
	return s


func _polygons(shape: StuntsShape) -> Array:
	var polys: Array = []
	for prim in shape.prims:
		var idx: PackedInt32Array = prim.indices
		if prim.type >= 3 and prim.type <= 10:
			var p := PackedVector2Array()
			for i in idx:
				var v := shape.verts[i]
				p.append(Vector2(v.x, v.z))
				height = maxf(height, v.y)
			polys.append(p)
		elif prim.type == StuntsShape.PRIM_WHEEL:
			var c0 := shape.verts[idx[0]]
			var a := shape.verts[idx[1]] - c0
			var b := shape.verts[idx[2]] - c0
			var d := shape.verts[idx[3]] - c0
			var ring := PackedVector2Array()
			var other := PackedVector2Array()
			for k in ROUND_POINTS:
				var ang := TAU * k / ROUND_POINTS
				var q := Vector2(c0.x + a.x * cos(ang) + b.x * sin(ang), c0.z + a.z * cos(ang) + b.z * sin(ang))
				ring.append(q)
				other.append(q + Vector2(d.x, d.z))
			polys.append(ring)
			polys.append(other)
			for k in ROUND_POINTS:
				var n := (k + 1) % ROUND_POINTS
				polys.append(PackedVector2Array([ring[k], ring[n], other[n], other[k]]))
		elif prim.type == StuntsShape.PRIM_SPHERE:
			var c := shape.verts[idx[0]]
			var r := (shape.verts[idx[1]] - c).length()
			var ring := PackedVector2Array()
			for k in ROUND_POINTS:
				var ang := TAU * k / ROUND_POINTS
				ring.append(Vector2(c.x + r * cos(ang), c.z + r * sin(ang)))
			polys.append(ring)
	return polys


func _build(shape: StuntsShape) -> void:
	var polys := _polygons(shape)
	for p in polys:
		for v in p:
			min_x = minf(min_x, v.x)
			max_x = maxf(max_x, v.x)
			min_z = minf(min_z, v.y)
			max_z = maxf(max_z, v.y)
	var sx := (WIDTH - 2 * BORDER) / (max_x - min_x)
	var sz := (LENGTH - 2 * BORDER) / (max_z - min_z)
	min_x -= BORDER / sx
	max_x += BORDER / sx
	min_z -= BORDER / sz
	max_z += BORDER / sz
	_image = Image.create(WIDTH, LENGTH, false, Image.FORMAT_L8)
	for p in polys:
		_fill(p, sx, sz)
	var shader := Shader.new()
	shader.code = SHADER_CODE % [str(PUSH), ShapeMesh.H_STRETCH]
	_material.shader = shader
	_material.set_shader_parameter("mask", ImageTexture.create_from_image(_image))
	_material.set_shader_parameter("bounds", Vector4(min_x, min_z, max_x, max_z))
	_material.set_shader_parameter("opacity", MAX_OPACITY)
	node = MeshInstance3D.new()
	node.mesh = _quad()
	node.material_override = _material
	node.cast_shadow = GeometryInstance3D.SHADOW_CASTING_SETTING_OFF


## Scan fills a polygon (even-odd) into the mask; texel (column, row) = (x, z) in shape units.
func _fill(p: PackedVector2Array, sx: float, sz: float) -> void:
	var lo := 1e9
	var hi := -1e9
	for v in p:
		lo = minf(lo, v.y)
		hi = maxf(hi, v.y)
	var r0 := maxi(0, int(floor((lo - min_z) * sz - 0.5)))
	var r1 := mini(LENGTH - 1, int(ceil((hi - min_z) * sz + 0.5)))
	for row in range(r0, r1 + 1):
		var z := min_z + (row + 0.5) / sz
		var xs: Array[float] = []
		for i in p.size():
			var a := p[i]
			var b := p[(i + 1) % p.size()]
			if (a.y > z) != (b.y > z):
				xs.append(a.x + (b.x - a.x) * (z - a.y) / (b.y - a.y))
		xs.sort()
		for k in range(0, xs.size() - 1, 2):
			var c0 := maxi(0, int(round((xs[k] - min_x) * sx - 0.5)))
			var c1 := mini(WIDTH - 1, int(round((xs[k + 1] - min_x) * sx - 0.5)))
			for col in range(c0, c1 + 1):
				_image.set_pixel(col, row, Color(1, 1, 1))


## A flat quad on the contact plane (y = -6) covering the mask plus the largest light offset.
func _quad() -> ArrayMesh:
	var reach := _offset_limit()
	var x0 := min_x - reach
	var x1 := max_x + reach
	var z0 := min_z - reach
	var z1 := max_z + reach
	var y := (GROUND + _ground_offset + LIFT) * ShapeMesh.SCALE
	var a := Vector3(x0 * ShapeMesh.SCALE, y, -z0 * ShapeMesh.SCALE)
	var b := Vector3(x1 * ShapeMesh.SCALE, y, -z0 * ShapeMesh.SCALE)
	var c := Vector3(x1 * ShapeMesh.SCALE, y, -z1 * ShapeMesh.SCALE)
	var d := Vector3(x0 * ShapeMesh.SCALE, y, -z1 * ShapeMesh.SCALE)
	var arrays := []
	arrays.resize(Mesh.ARRAY_MAX)
	arrays[Mesh.ARRAY_VERTEX] = PackedVector3Array([a, b, c, a, c, d])
	var mesh := ArrayMesh.new()
	mesh.add_surface_from_arrays(Mesh.PRIMITIVE_TRIANGLES, arrays)
	return mesh


func _offset_limit() -> float:
	return minf((max_x - min_x) * 0.5, (max_z - min_z) * 0.5) * OFFSET_LIMIT_SCALE


## Moves the shadow along the sun's horizontal direction (world +Z, north), in the car's own axes.
## `car_basis` is the car node's basis (Godot axes).
func update(car_basis: Basis) -> void:
	var local := car_basis.inverse() * Vector3(0, 0, -1)
	var dir := Vector2(local.x, -local.z)
	var length := dir.length()
	if length > 1e-6:
		dir /= length
	var off := minf((GAP + height * HEIGHT_SCALE) * SUN_COTANGENT, _offset_limit()) * length
	_material.set_shader_parameter("offset", dir * off)
