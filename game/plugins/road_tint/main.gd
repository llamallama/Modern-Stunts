extends StuntsPlugin
## Road tint plugin: tints the road tile or tiles a car must reach next, per
## view, after a crash, a spin or a wrong turn, until it is back on the path
## facing the right way; option always keeps a faint tint on it.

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

const RoadMesh := preload("road_mesh.gd")

## One view's state (seat 0, or 1 a split screen's second player's).
class Seat:
	extends RefCounted
	var view_root := 0
	## Path piece -> {nodes, material, alpha}.
	var pieces := {}
	var lost := false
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
		s.lost = false
		s.crash_at = -1.0
		s.off_for = 0.0
	var dt := clampf(t - s.last_time, 0.0, 0.25) if s.last_time >= 0.0 else 0.0
	s.last_time = t
	var car: Dictionary = f["cars"][f["followed"]]
	var piece: int = car["piece"]
	var targets := {}
	if not path.is_empty() and not f["demo"] and piece >= 0:
		targets = _targets(s, f, car, piece, t, dt)
	else:
		s.lost = false
		s.crash_at = -1.0
		s.off_for = 0.0
	_show(s, f, targets, dt)


## Piece -> strength of the tint it should have now.
func _targets(s: Seat, f: Dictionary, car: Dictionary, piece: int, t: float, dt: float) -> Dictionary:
	var path := s.path
	var body: Vector3 = car["body"]
	var here := Vector2i(floori(body.x) >> 10, floori(body.z) >> 10)
	var on_expected: bool = path[piece].tiles.has_point(here)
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
	if crashed and t - s.crash_at >= CRASH_DELAY:
		s.lost = true
	var on_path := on_expected
	for n: int in weights:
		on_path = on_path or path[n].tiles.has_point(here)
	s.off_for = s.off_for + dt if not crashed and not on_path else 0.0
	var arrow: int = car["arrow"]
	if car["going_back"] or arrow == 3 or s.off_for >= OFF_GRACE:
		s.lost = true
	elif not crashed and on_expected and arrow == 0:
		s.lost = false
	var strength := LOST if s.lost else (FAINT if get_option("always") else 0.0)
	var targets := {}
	if strength > 0.0:
		for n: int in weights:
			targets[n] = strength * weights[n]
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
		var goal: float = targets.get(n, 0.0)
		var alpha: float = e.alpha
		e.alpha = alpha + clampf(goal - alpha, -dt / FADE_OUT, dt / FADE_IN)
		if goal == 0.0 and e.alpha <= 0.001:
			_free(e)
			s.pieces.erase(n)
			continue
		e.material.set_shader_parameter("strength", e.alpha)
		e.material.set_shader_parameter("time", time)
		for node: MeshInstance3D in e.nodes:
			node.visible = e.alpha > 0.001


## The piece's drawings (its element and overlay) with a tint mesh each.
func _make(s: Seat, f: Dictionary, n: int) -> Dictionary:
	var e: Dictionary = s.path[n]
	var drawings: Array = (f["tile_drawings"] as Callable).call(e.col, e.row)
	var material := _material()
	var nodes := []
	for d: Dictionary in drawings:
		var mesh := _mesh(d)
		if mesh == null or not is_instance_valid(d["node"]):
			continue
		var node := MeshInstance3D.new()
		node.mesh = mesh
		node.material_override = material
		node.transform = (d["node"] as Node3D).transform
		node.visible = false
		(f["root"] as Node3D).add_child(node)
		nodes.append(node)
	if nodes.is_empty():
		return {}
	return {"nodes": nodes, "material": material, "alpha": 0.0}


func _mesh(d: Dictionary) -> ArrayMesh:
	var key := "%s/%d" % [d["shape_name"], d["paint"]]
	if not _meshes.has(key):
		_meshes[key] = RoadMesh.build(d["shape"], d["paint"]) if d["shape"] != null else null
	return _meshes[key]


func _material() -> ShaderMaterial:
	if _shader == null:
		_shader = Shader.new()
		_shader.code = SHADER % [str(TrackMesh.LAYER_DEPTH_PUSH), str(TrackMesh.LAYER_DEPTH_BIAS), ShapeMesh.H_STRETCH]
	var material := ShaderMaterial.new()
	material.shader = _shader
	material.set_shader_parameter("tint", Vector3(TINT.r, TINT.g, TINT.b))
	return material


static func _free(e: Dictionary) -> void:
	for node: MeshInstance3D in e.nodes:
		if is_instance_valid(node):
			node.queue_free()


func _drop(s: Seat) -> void:
	for n: int in s.pieces:
		_free(s.pieces[n])
	s.pieces.clear()
	s.lost = false
	s.crash_at = -1.0
	s.off_for = 0.0
	s.last_time = -1.0
	s.path = []
	s.cover = {}
