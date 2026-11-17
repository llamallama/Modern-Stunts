extends StuntsPlugin
## A view plugin of the race_scene and race_frame hooks: a ribbon behind the player's car, drawn as
## an ImmediateMesh in the race's 3D scene (scene["root"]). Each picture (race_frame) adds the car's
## rear at its drawn pose (cars[0]'s transform) to a list of points, kept for a time that its
## "Length" setting sets; the ribbon lies flat just above the car's underside, as wide as the speed
## and fading towards its tail, from blue at 30 mph to white-hot past 150 (or a rainbow). It empties
## under 20 mph, after a crash and when the car jumps (a replay's jump, a restart). View only.
## No flags or env vars.

## Below this the trail fades out.
const MIN_MPH := 20.0
## A jump of the car (scene units) larger than this starts the trail again.
const JUMP := 8.0
## Points closer than this (scene units) are not added.
const SPACING := 0.25

var _mesh: ImmediateMesh
var _node: MeshInstance3D
## [position, side (unit vector), mph, time]
var _points: Array = []


func _race_scene(scene: Dictionary) -> void:
	_mesh = ImmediateMesh.new()
	_node = MeshInstance3D.new()
	_node.mesh = _mesh
	_node.cast_shadow = GeometryInstance3D.SHADOW_CASTING_SETTING_OFF
	var material := StandardMaterial3D.new()
	material.shading_mode = BaseMaterial3D.SHADING_MODE_UNSHADED
	material.vertex_color_use_as_albedo = true
	material.transparency = BaseMaterial3D.TRANSPARENCY_ALPHA
	material.cull_mode = BaseMaterial3D.CULL_DISABLED
	material.blend_mode = BaseMaterial3D.BLEND_MODE_ADD
	_node.material_override = material
	(scene["root"] as Node3D).add_child(_node)
	_points.clear()


func _race_frame(frame: Dictionary) -> void:
	if _node == null or not is_instance_valid(_node):
		return
	var car: Dictionary = frame["cars"][0]
	var pose: Transform3D = car["transform"]
	var now := Time.get_ticks_msec() / 1000.0
	var mph: float = car["mph"]
	# the car's rear, just above the ground (+z of the drawn car points backwards)
	var rear := pose.origin + pose.basis.z.normalized() * 0.9 + pose.basis.y.normalized() * 0.08
	var side := pose.basis.x.normalized()
	if int(car["crash"]) != 0 or (not _points.is_empty() and rear.distance_to(_points[-1][0]) > JUMP):
		_points.clear()
	if mph >= MIN_MPH and int(car["crash"]) == 0 and (_points.is_empty() or rear.distance_to(_points[-1][0]) > SPACING):
		_points.append([rear, side, mph, now])
	var keep := 0.15 * int(get_option("length"))
	while not _points.is_empty() and now - _points[0][3] > keep:
		_points.pop_front()
	_draw(now, keep)


func _race_end(_race: Dictionary) -> void:
	_points.clear()


func _draw(now: float, keep: float) -> void:
	_mesh.clear_surfaces()
	if _points.size() < 2:
		return
	var rainbow := bool(get_option("rainbow"))
	_mesh.surface_begin(Mesh.PRIMITIVE_TRIANGLE_STRIP)
	for i in _points.size():
		var p: Array = _points[i]
		var age := clampf((now - p[3]) / keep, 0.0, 1.0)
		var mph: float = p[2]
		var width := clampf(mph / 200.0, 0.1, 0.8) * (1.0 - age * 0.6)
		var color := _color(mph, i, rainbow)
		color.a = (1.0 - age) * clampf((mph - MIN_MPH) / 20.0, 0.0, 1.0) * 0.85
		_mesh.surface_set_color(color)
		_mesh.surface_add_vertex(p[0] - p[1] * width)
		_mesh.surface_set_color(color)
		_mesh.surface_add_vertex(p[0] + p[1] * width)
	_mesh.surface_end()


## Blue at 30 mph through orange to white past 150; or a rainbow along the ribbon.
static func _color(mph: float, i: int, rainbow: bool) -> Color:
	if rainbow:
		return Color.from_hsv(fmod(i * 0.035, 1.0), 0.9, 1.0)
	var t := clampf((mph - 30.0) / 120.0, 0.0, 1.0)
	if t < 0.5:
		return Color(0.1, 0.4, 1.0).lerp(Color(1.0, 0.45, 0.05), t * 2.0)
	return Color(1.0, 0.45, 0.05).lerp(Color(1.0, 1.0, 0.9), t * 2.0 - 1.0)
