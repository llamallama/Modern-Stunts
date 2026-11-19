class_name SkyView
extends RefCounted
## The horizon (skybox_op): a full-screen quad drawn first, the scenery file's skyline strips, the 8 clouds.

## The clouds are drawn this many times as far and as big (the same on screen), inside the far plane.
const CLOUD_SCALE := 9.0

var _view: TrackView
var _horizon: Horizon
var _sky_material: ShaderMaterial
var _cloud_nodes: Array[MeshInstance3D] = []
## run_game_random: restunts.c sets get_kevinrandom() << 3 when a race starts; it turns the clouds around the horizon.
var _cloud_random := 0
## The horizon drawn at any tilt (Horizon.tilted, Chocolate Stunts' way; not in the original): the
## strips on the tilted horizon line wherever it crosses the view, where skybox_op draws them in steps
## or leaves them out. Set by a plugin before build (ViewRegistry's sky_view entry); false: the original's.
var continuous := false


func _init(view: TrackView) -> void:
	_view = view


## The shader of the horizon: `Horizon.plan` says which part of the 3D view is sky and ground and how the
## skyline strips sit on it; this draws it per pixel in the original's 320x200 picture (columns vh / 240
## wide, rows vh / 200 tall, the 4:3 picture in the middle of the window, the panorama continuing to the sides).
## With Horizon.sharp (pano_scale > 1) each original pixel of the strips shows that many of its pixels.
const SKY_SHADER := """
shader_type canvas_item;
uniform sampler2D pano : filter_nearest, repeat_disable;
uniform vec4 sky_col;
uniform vec4 grd_col;
uniform vec2 view_size = vec2(1920.0, 1080.0);
uniform float col_px = 1.0;
uniform float row_px = 1.0;
uniform int mode = 0;
uniform int skyheight = 0;
uniform int slices = 1;
uniform int y0 = 0;
uniform int dy = 0;
uniform vec2 p1 = vec2(0.0);
uniform vec2 p2 = vec2(0.0);
uniform float param = 1.0;
uniform int heading = 0;
uniform int pano_h = 1;
uniform int pano_scale = 1;
uniform vec2 t_center = vec2(160.0, 100.0);
uniform float t_ny = 1.0;
uniform float t_along_y = 0.0;
uniform float t_above_x = 0.0;
uniform float t_horizon = 0.0;
uniform float t_length = 1.0;
uniform float t_phase = 0.0;
vec4 tilted(vec2 q) {
	vec2 r = q - t_center;
	float above = t_horizon - t_ny * r.y + t_above_x * r.x;
	if (t_length <= 0.0 || above <= 0.0 || above > float(pano_h)) {
		return above > 0.0 ? sky_col : grd_col;
	}
	float along = mod(t_phase + t_along_y * r.y + t_ny * r.x, 1024.0);
	vec2 s = vec2(along, float(pano_h) - above) * float(pano_scale);
	ivec2 at = clamp(ivec2(floor(s)), ivec2(0), ivec2(1024 * pano_scale - 1, pano_h * pano_scale - 1));
	vec4 t = texelFetch(pano, at, 0);
	return t.a > 0.5 ? vec4(t.rgb, 1.0) : sky_col;
}
vec4 strips(int col, int row, int sh, vec2 sub_px) {
	int tr = row - sh + pano_h;
	if (tr < 0) {
		return sky_col;
	}
	float pc = mod(float(col - heading - 512), 1024.0);
	ivec2 at = ivec2(int(pc), tr) * pano_scale + ivec2(floor(sub_px * float(pano_scale)));
	vec4 t = texelFetch(pano, at, 0);
	return t.a > 0.5 ? vec4(t.rgb, 1.0) : sky_col;
}
void fragment() {
	vec2 px = FRAGCOORD.xy;
	float ox = 160.0 + (px.x - view_size.x * 0.5) / col_px;
	float oy = px.y / row_px;
	int col = int(floor(ox));
	int row = int(floor(oy));
	vec2 sub_px = vec2(ox, oy) - floor(vec2(ox, oy));
	vec4 c = sky_col;
	if (mode == 1) {
		c = grd_col;
	} else if (mode == 2) {
		c = row >= skyheight ? grd_col : strips(col, row, skyheight, sub_px);
	} else if (mode == 3) {
		int i = 0;
		for (int k = 0; k < 32; k++) {
			if (k >= slices - 1) {
				i = slices - 1;
				break;
			}
			if (col < (320 * (k + 1)) / slices) {
				i = k;
				break;
			}
		}
		if (col < 0) {
			i = 0;
		}
		float t = float(dy) * float(i) / float(slices);
		int sh = y0 + int(trunc(t));
		c = row >= sh ? grd_col : strips(col, row, sh, sub_px);
	} else if (mode == 4) {
		c = row < skyheight ? grd_col : sky_col;
	} else if (mode == 6) {
		c = tilted(vec2(ox, oy));
	} else if (mode == 5) {
		vec2 q = vec2(float(col) + 0.5, float(row) + 0.5);
		float side = (p2.x - p1.x) * (q.y - p1.y) - (p2.y - p1.y) * (q.x - p1.x);
		c = side * param < 0.0 ? grd_col : sky_col;
	}
	COLOR = vec4(c.rgb, 1.0);
}
"""


func build(world_env: WorldEnvironment, flags: Dictionary) -> void:
	var data := _view.data
	_horizon = Horizon.load_dir(_view.data_dir, _view.track.skybox, data.palette)
	if _horizon == null:
		push_error("Cannot load the scenery file of skybox %d" % _view.track.skybox)
		return
	var shader := Shader.new()
	shader.code = SKY_SHADER
	_sky_material = ShaderMaterial.new()
	_sky_material.shader = shader
	_sky_material.set_shader_parameter("sky_col", _view.meshes.material_color(17))
	_sky_material.set_shader_parameter("grd_col", _view.meshes.material_color(16))
	var sharp := _horizon.sharp != null
	_sky_material.set_shader_parameter("pano", ImageTexture.create_from_image(_horizon.sharp if sharp else _horizon.panorama))
	_sky_material.set_shader_parameter("pano_scale", _horizon.sharp_scale if sharp else 1)
	_sky_material.set_shader_parameter("pano_h", _horizon.max_height)
	# drawn behind the 3D scene: the environment's canvas background (layers up to -1)
	var layer := CanvasLayer.new()
	layer.layer = -1
	var rect := ColorRect.new()
	rect.set_anchors_preset(Control.PRESET_FULL_RECT)
	rect.material = _sky_material
	layer.add_child(rect)
	_view.add_child(layer)
	world_env.environment.background_mode = Environment.BG_CANVAS
	world_env.environment.background_canvas_max_layer = -1
	for i in 8:
		var cloud := MeshInstance3D.new()
		cloud.visible = false
		_view.add_child(cloud)
		_cloud_nodes.append(cloud)
	_cloud_random = (randi() & 0xFFFF) << 3
	if Debug.ENABLED and flags.has("cloud-random"):
		_cloud_random = int(flags["cloud-random"])  # --cloud-random=N: run_game_random, to see the same clouds again
	RenderingServer.frame_pre_draw.connect(_update)


## skybox_op and the 8 cloud shapes of frame.c for this frame's camera. The camera's heading, pitch and roll
## in the original's units and signs.
## The roll counts only between 2 and 0x3FE (car_rot_z_3); the angles are whole units as in the original.
func _update() -> void:
	if not is_instance_valid(_view):
		return  # kept past its TrackView: the global signal still calls it
	var camera := _view.camera
	if _horizon == null or camera == null or not _view.is_inside_tree():
		return
	var euler := camera.global_basis.get_euler(EULER_ORDER_YXZ)
	var u := 1024.0 / TAU
	var heading := roundi(euler.y * u) & 0x3FF
	var pitch := roundi(euler.x * u)
	var roll := roundi(-euler.z * u) & 0x3FF
	if roll <= 1 or roll >= 0x3FF:
		roll = 0
	var cam_y := floori(camera.global_position.y / ShapeMesh.SCALE)
	var view := _view.drive_camera.view_rows()
	var rows := _view.drive_camera.projection_rows()
	var plan := Horizon.plan(cam_y, pitch, roll, view.x, view.x + view.y, rows)
	var size := _view.get_viewport().get_visible_rect().size
	_sky_material.set_shader_parameter("view_size", size)
	_sky_material.set_shader_parameter("col_px", size.y / 240.0)
	_sky_material.set_shader_parameter("row_px", size.y / 200.0)
	_sky_material.set_shader_parameter("heading", heading)
	_sky_material.set_shader_parameter("param", float(plan.param))
	var modes := {"sky": 0, "ground": 1, "flat": 2, "steps": 3, "ground_above": 4, "line": 5}
	_sky_material.set_shader_parameter("mode", 6 if continuous else modes[plan.mode])
	if continuous:
		var t := Horizon.tilted(cam_y, heading, pitch, roll, rows)
		for key: String in ["center", "ny", "along_y", "above_x", "horizon", "length", "phase"]:
			_sky_material.set_shader_parameter("t_" + key, t[key])
	_sky_material.set_shader_parameter("skyheight", plan.skyheight)
	if plan.mode == "steps":
		_sky_material.set_shader_parameter("slices", plan.slices)
		_sky_material.set_shader_parameter("y0", plan.y0)
		_sky_material.set_shader_parameter("dy", plan.dy)
	if plan.mode == "line":
		_sky_material.set_shader_parameter("p1", plan.p1)
		_sky_material.set_shader_parameter("p2", plan.p2)
	# frame.c draws the clouds only at the highest detail level, which is the only one here
	for node in _cloud_nodes:
		node.visible = false
	var clouds := Horizon.clouds(cam_y, heading, pitch, roll, _cloud_random)
	for i in clouds.size():
		var node := _cloud_nodes[i]
		node.mesh = _view.track_meshes.get_mesh(clouds[i].shape, 0)
		# the shape is turned by the same matrix as its position (heading cancels), original axes -> Godot's (x, y, -z).
		# It is placed CLOUD_SCALE times as far and as big, which looks the same, so that the camera's far plane does not cut it.
		var bx := _to_godot(Horizon.level_matrix_apply(_to_godot(Vector3.RIGHT), pitch, roll))
		var by := _to_godot(Horizon.level_matrix_apply(_to_godot(Vector3.UP), pitch, roll))
		var bz := _to_godot(Horizon.level_matrix_apply(_to_godot(Vector3.BACK), pitch, roll))
		var local := Transform3D(Basis(bx, by, bz) * CLOUD_SCALE, _to_godot(clouds[i].pos) * ShapeMesh.SCALE * CLOUD_SCALE)
		node.global_transform = camera.global_transform * local
		node.visible = node.mesh != null


func _to_godot(v: Vector3) -> Vector3:
	return Vector3(v.x, v.y, -v.z)
