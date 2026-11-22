extends StuntsPlugin
## Path indicator plugin: after a crash, a spin or a wrong turn, each view tints
## the road tile its car must reach next and floats an arrow over it until the
## car gets there. Option always keeps a faint tint on that tile.

const TINT := Color(0.8, 1.0, 0.25)
const LOST := 0.55
const FAINT := 0.18
## Weight of the tile past a crossing, whose road is easy to take wrongly.
const AHEAD := 0.5
## Seconds.
const CRASH_DELAY := 1.5
const OFF_GRACE := 0.75
const FADE_IN := 0.3
const FADE_OUT := 0.5
## The arrow's tip above the road, in Godot units (a tile is 10.24).
const ARROW_LIFT := 3.0
const SHADER := """
shader_type spatial;
render_mode unshaded, blend_add, cull_disabled, depth_draw_never;
uniform vec3 tint;
uniform float strength;
uniform float time;
void vertex() {
	vec3 v = (MODELVIEW_MATRIX * vec4(VERTEX, 1.0)).xyz;
	v -= normalize(v) * UV.x * %s;
	v *= 1.0 - UV.x * %s;
	POSITION = PROJECTION_MATRIX * vec4(v, 1.0);
	POSITION.x *= %s;
	vec3 eye = (inverse(MODELVIEW_MATRIX) * vec4(0.0, 0.0, 0.0, 1.0)).xyz;
	if (UV.y < 0.5 && dot(CUSTOM0.xyz, eye) - CUSTOM0.w <= 0.0)
		POSITION = vec4(2.0, 2.0, 2.0, 1.0);
}
void fragment() {
	ALBEDO = tint;
	ALPHA = strength * (0.8 + 0.2 * sin(time * 5.0));
}
"""
## Faces the camera but keeps the world's up, bobs, and draws over everything
## so hills and buildings never hide it.
const ARROW_SHADER := """
shader_type spatial;
render_mode unshaded, blend_mix, cull_disabled, depth_test_disabled, depth_draw_never;
uniform vec3 tint;
uniform float strength;
uniform float time;
void vertex() {
	vec3 centre = (MODELVIEW_MATRIX * vec4(0.0, 0.0, 0.0, 1.0)).xyz;
	vec3 up = normalize((VIEW_MATRIX * vec4(0.0, 1.0, 0.0, 0.0)).xyz);
	vec3 side = cross(up, vec3(0.0, 0.0, 1.0));
	side = length(side) > 0.01 ? normalize(side) : vec3(1.0, 0.0, 0.0);
	float bob = 0.6 * sin(time * 3.0);
	vec3 v = centre + side * VERTEX.x + up * (VERTEX.y + bob);
	POSITION = PROJECTION_MATRIX * vec4(v, 1.0);
	POSITION.x *= %s;
}
void fragment() {
	ALBEDO = tint * COLOR.r;
	ALPHA = strength;
}
"""
## A down-pointing arrow, tip at the origin: head then shaft.
const ARROW := [
	Vector2(0.0, 0.0), Vector2(2.2, 2.8), Vector2(0.8, 2.8), Vector2(0.8, 6.0),
	Vector2(-0.8, 6.0), Vector2(-0.8, 2.8), Vector2(-2.2, 2.8),
]

const RoadMesh := preload("road_mesh.gd")

## One view's state (seat 0, or 1 a split screen's second player's).
class Seat:
	extends RefCounted
	var view_root := 0
	## Path piece -> {nodes, material, alpha, arrow, arrow_material, arrow_alpha}.
	var pieces := {}
	var lost := false
	## While lost: the piece the car was on and the pieces that end it.
	var lost_from := -1
	var lost_goal := {}
	var crash_at := -1.0
	var off_for := 0.0
	var last_time := -1.0
	var path: Array = []
	## Tile -> how many path pieces cover it.
	var cover := {}


var _seats: Array[Seat] = [Seat.new(), Seat.new()]
## "shape/paint" -> ArrayMesh, shared by the seats; null for no road.
var _meshes := {}
var _shader: Shader
var _arrow_shader: Shader
var _arrow_mesh: ArrayMesh


func _plugin_unloading() -> void:
	for s in _seats:
		_drop(s)
	_meshes.clear()


func _race_frame(frame: Dictionary) -> void:
	_draw(_seats[0], frame)


func _seat_frame(frame: Dictionary) -> void:
	_draw(_seats[1], frame)


func _draw(s: Seat, f: Dictionary) -> void:
	var root: Node3D = f["root"]
	if root.get_instance_id() != s.view_root:
		_drop(s)
		s.view_root = root.get_instance_id()
	var path: Array = f["path"]
	if not is_same(path, s.path):
		s.path = path
		s.cover = _cover(path)
	var t: float = f["time"]
	if t < s.last_time:
		_reset(s)
	var dt := clampf(t - s.last_time, 0.0, 0.25) if s.last_time >= 0.0 else 0.0
	s.last_time = t
	var car: Dictionary = f["cars"][f["followed"]]
	var piece: int = car["piece"]
	var targets := {}
	if not path.is_empty() and not f["demo"] and not f["replaying"] and piece >= 0:
		targets = _targets(s, car, piece, t, dt)
	else:
		_reset(s)
	_show(s, f, targets, dt)


## Piece -> Vector2(tint strength, arrow strength) it should have now.
func _targets(s: Seat, car: Dictionary, piece: int, t: float, dt: float) -> Dictionary:
	var path := s.path
	var body: Vector3 = car["body"]
	var here := Vector2i(floori(body.x) >> 10, floori(body.z) >> 10)
	var weights := {}
	for key in ["next", "fork"]:
		var n: int = path[piece][key]
		if n < 0:
			continue
		weights[n] = 1.0
		if _crossing(s, n) and path[n].next >= 0:
			weights[path[n].next] = maxf(weights.get(path[n].next, 0.0), AHEAD)
	var crashed: bool = car["crash"] != 0
	if not crashed:
		s.crash_at = -1.0
	elif s.crash_at < 0.0:
		s.crash_at = t
	var on_path: bool = path[piece].tiles.has_point(here)
	for n: int in weights:
		on_path = on_path or path[n].tiles.has_point(here)
	s.off_for = s.off_for + dt if not crashed and not on_path else 0.0
	var wrong: bool = car["going_back"] or car["arrow"] == 3
	if s.lost and piece != s.lost_from:
		if s.lost_goal.has(piece) and not crashed and not wrong:
			s.lost = false
		else:
			s.lost_from = piece
			s.lost_goal = weights
	var crash_lost := crashed and t - s.crash_at >= CRASH_DELAY
	if wrong or s.off_for >= OFF_GRACE or crash_lost:
		if not s.lost:
			s.lost_from = piece
			s.lost_goal = weights
		s.lost = true
	var strength := LOST if s.lost else (FAINT if get_option("always") else 0.0)
	var arrow := 1.0 if s.lost and get_option("arrow") else 0.0
	var targets := {}
	if strength > 0.0:
		for n: int in weights:
			var w: float = weights[n]
			targets[n] = Vector2(strength * w, arrow if w == 1.0 else 0.0)
	return targets


## Tiles shared by several pieces: where roads cross or meet.
static func _cover(path: Array) -> Dictionary:
	var cover := {}
	for e: Dictionary in path:
		var r: Rect2i = e.tiles
		for y in range(r.position.y, r.end.y):
			for x in range(r.position.x, r.end.x):
				cover[y * 64 + x] = cover.get(y * 64 + x, 0) + 1
	return cover


static func _crossing(s: Seat, n: int) -> bool:
	var r: Rect2i = s.path[n].tiles
	for y in range(r.position.y, r.end.y):
		for x in range(r.position.x, r.end.x):
			if s.cover.get(y * 64 + x, 0) > 1:
				return true
	return false


func _show(s: Seat, f: Dictionary, targets: Dictionary, dt: float) -> void:
	for n: int in targets:
		if not s.pieces.has(n):
			var made := _make(s, f, n)
			if not made.is_empty():
				s.pieces[n] = made
	var time: float = f["time"]
	for n: int in s.pieces.keys():
		var e: Dictionary = s.pieces[n]
		var goal: Vector2 = targets.get(n, Vector2.ZERO)
		e.alpha = _fade(e.alpha, goal.x, dt)
		e.arrow_alpha = _fade(e.arrow_alpha, goal.y, dt)
		if goal == Vector2.ZERO and e.alpha <= 0.001 and e.arrow_alpha <= 0.001:
			_free(e)
			s.pieces.erase(n)
			continue
		e.material.set_shader_parameter("strength", e.alpha)
		e.material.set_shader_parameter("time", time)
		for node: MeshInstance3D in e.nodes:
			node.visible = e.alpha > 0.001
		e.arrow_material.set_shader_parameter("strength", e.arrow_alpha)
		e.arrow_material.set_shader_parameter("time", time)
		e.arrow.visible = e.arrow_alpha > 0.001


static func _fade(alpha: float, goal: float, dt: float) -> float:
	return alpha + clampf(goal - alpha, -dt / FADE_OUT, dt / FADE_IN)


## The piece's drawings (its element and overlay) with a tint mesh each, and
## the arrow over the piece's centre.
func _make(s: Seat, f: Dictionary, n: int) -> Dictionary:
	var e: Dictionary = s.path[n]
	var drawings: Array = (f["tile_drawings"] as Callable).call(e.col, e.row)
	var material := _material()
	var root: Node3D = f["root"]
	var nodes := []
	var height := 0.0
	for d: Dictionary in drawings:
		var mesh := _mesh(d)
		if mesh == null or not is_instance_valid(d["node"]):
			continue
		var node := MeshInstance3D.new()
		node.mesh = mesh
		node.material_override = material
		node.transform = (d["node"] as Node3D).transform
		node.visible = false
		root.add_child(node)
		nodes.append(node)
		height = node.position.y
	if nodes.is_empty():
		return {}
	var centre: Vector2 = e.centre * ShapeMesh.SCALE
	var arrow := MeshInstance3D.new()
	arrow.mesh = _arrow()
	var arrow_material := _arrow_material()
	arrow.material_override = arrow_material
	arrow.position = Vector3(centre.x, height + ARROW_LIFT, -centre.y)
	arrow.visible = false
	root.add_child(arrow)
	return {
		"nodes": nodes, "material": material, "alpha": 0.0,
		"arrow": arrow, "arrow_material": arrow_material, "arrow_alpha": 0.0,
	}


func _mesh(d: Dictionary) -> ArrayMesh:
	var key := "%s/%d" % [d["shape_name"], d["paint"]]
	if not _meshes.has(key):
		_meshes[key] = RoadMesh.build(d["shape"], d["paint"]) if d["shape"] != null else null
	return _meshes[key]


## A dark outline a quarter larger, then the bright arrow in front of it.
func _arrow() -> ArrayMesh:
	if _arrow_mesh != null:
		return _arrow_mesh
	var points := PackedVector3Array()
	var colours := PackedColorArray()
	for layer in [[1.25, 0.15], [1.0, 1.0]]:
		var outline: Array = []
		for p: Vector2 in ARROW:
			outline.append((p - Vector2(0.0, 3.0)) * layer[0] + Vector2(0.0, 3.0))
		var triangles := [[0, 1, 6], [2, 3, 4], [2, 4, 5]]
		for tri: Array in triangles:
			for i: int in tri:
				points.append(Vector3(outline[i].x, outline[i].y, 0.0))
				colours.append(Color(layer[1], layer[1], layer[1]))
	var arrays := []
	arrays.resize(Mesh.ARRAY_MAX)
	arrays[Mesh.ARRAY_VERTEX] = points
	arrays[Mesh.ARRAY_COLOR] = colours
	_arrow_mesh = ArrayMesh.new()
	_arrow_mesh.add_surface_from_arrays(Mesh.PRIMITIVE_TRIANGLES, arrays)
	_arrow_mesh.custom_aabb = AABB(Vector3(-4.0, -4.0, -4.0), Vector3(8.0, 14.0, 8.0))
	return _arrow_mesh


func _material() -> ShaderMaterial:
	if _shader == null:
		_shader = Shader.new()
		_shader.code = SHADER % [str(TrackMesh.LAYER_DEPTH_PUSH), str(TrackMesh.LAYER_DEPTH_BIAS), ShapeMesh.H_STRETCH]
	var material := ShaderMaterial.new()
	material.shader = _shader
	material.set_shader_parameter("tint", Vector3(TINT.r, TINT.g, TINT.b))
	return material


func _arrow_material() -> ShaderMaterial:
	if _arrow_shader == null:
		_arrow_shader = Shader.new()
		_arrow_shader.code = ARROW_SHADER % ShapeMesh.H_STRETCH
	var material := ShaderMaterial.new()
	material.shader = _arrow_shader
	material.set_shader_parameter("tint", Vector3(TINT.r, TINT.g, TINT.b))
	return material


static func _free(e: Dictionary) -> void:
	for node: MeshInstance3D in e.nodes:
		if is_instance_valid(node):
			node.queue_free()
	if is_instance_valid(e.arrow):
		e.arrow.queue_free()


static func _reset(s: Seat) -> void:
	s.lost = false
	s.lost_from = -1
	s.lost_goal = {}
	s.crash_at = -1.0
	s.off_for = 0.0


func _drop(s: Seat) -> void:
	for n: int in s.pieces:
		_free(s.pieces[n])
	s.pieces.clear()
	_reset(s)
	s.last_time = -1.0
	s.path = []
	s.cover = {}
