class_name SkyView
extends RefCounted
## The horizon (skybox_op), drawn behind the scene at any tilt as Chocolate
## does, and frame.c's 8 clouds.

## Clouds drawn this many times as far and as big, inside the far plane.
const CLOUD_SCALE := 9.0

var _view: TrackView
var _horizon: Horizon
var _sky_material: ShaderMaterial
var _cloud_nodes: Array[MeshInstance3D] = []
## The canvas's ground takes the shading stage (ViewRegistry.shading).
var _shaded_ground := false
## run_game_random: get_kevinrandom() << 3 at race start turns the clouds.
var _cloud_random := 0


func _init(view: TrackView) -> void:
	_view = view


## With a shading stage's `ground`: the ground's colour through the stage at
## the point on height 0 a pixel shows; the drawings stretch x (H_STRETCH).
const GROUND_CODE := """
uniform mat4 ground_from_screen;
uniform vec3 ground_eye;
uniform float ground_stretch = 1.0;
uniform int ground_seat = 0;
vec3 ground_colour(vec2 px, vec3 colour) {
	vec2 ndc = vec2((px.x / view_size.x * 2.0 - 1.0) / ground_stretch, 1.0 - px.y / view_size.y * 2.0);
	vec4 far = ground_from_screen * vec4(ndc, 1.0, 1.0);
	vec3 ray = far.xyz / far.w - ground_eye;
	if (ray.y >= 0.0)
		return colour;
	vec3 world = ground_eye + ray * (-ground_eye.y / ray.y);
	return stage_shade(colour, world, vec3(0.0, 1.0, 0.0), ground_seat);
}
"""
const GROUND_SHADED := "vec4(ground_colour(px, grd_col.rgb), 1.0)"

## DEVIATION (Chocolate's Horizon.tilted): per 320x200 pixel, the height above
## the line picks sky, ground or a strip row; the 4:3 picture sits centred.
const SKY_SHADER := """
shader_type canvas_item;
uniform sampler2D pano : filter_nearest, repeat_disable;
uniform vec4 sky_col;
uniform vec4 grd_col;
uniform vec2 view_size = vec2(1920.0, 1080.0);
uniform float col_px = 1.0;
uniform float row_px = 1.0;
uniform int pano_h = 1;
uniform int pano_scale = 1;
uniform vec2 t_center = vec2(160.0, 100.0);
uniform float t_ny = 1.0;
uniform float t_along_y = 0.0;
uniform float t_above_x = 0.0;
uniform float t_horizon = 0.0;
uniform float t_length = 1.0;
uniform float t_phase = 0.0;
%s
void fragment() {
	vec2 px = FRAGCOORD.xy;
	vec2 r = vec2(160.0 + (px.x - view_size.x * 0.5) / col_px, px.y / row_px) - t_center;
	float above = t_horizon - t_ny * r.y + t_above_x * r.x;
	vec4 c = above > 0.0 ? sky_col : %s;
	if (t_length > 0.0 && above > 0.0 && above <= float(pano_h)) {
		float along = mod(t_phase + t_along_y * r.y + t_ny * r.x, 1024.0);
		vec2 s = vec2(along, float(pano_h) - above) * float(pano_scale);
		ivec2 at = clamp(ivec2(floor(s)), ivec2(0), ivec2(1024 * pano_scale - 1, pano_h * pano_scale - 1));
		vec4 t = texelFetch(pano, at, 0);
		if (t.a > 0.5) {
			c = vec4(t.rgb, 1.0);
		}
	}
	COLOR = vec4(c.rgb, 1.0);
}
"""


func build(world_env: WorldEnvironment, flags: Dictionary) -> void:
	var data := _view.data
	_horizon = Horizon.load_dir(_view.data_dir, _view.track.skybox, data.palette)
	if _horizon == null:
		push_warning("Cannot load the scenery file of skybox %d" % _view.track.skybox)
		return
	var shader := Shader.new()
	shader.code = SKY_SHADER % ["", "grd_col"]
	_sky_material = ShaderMaterial.new()
	_sky_material.shader = shader
	_sky_material.set_shader_parameter("sky_col", _view.meshes.material_color(17))
	_sky_material.set_shader_parameter("grd_col", _view.meshes.material_color(16))
	var sharp := _horizon.sharp != null
	_sky_material.set_shader_parameter("pano", ImageTexture.create_from_image(_horizon.sharp if sharp else _horizon.panorama))
	_sky_material.set_shader_parameter("pano_scale", _horizon.sharp_scale if sharp else 1)
	_sky_material.set_shader_parameter("pano_h", _horizon.max_height)
	# the environment's canvas background (layers up to -1)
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
	if _view.leader != null and _view.leader._sky != null:
		_cloud_random = _view.leader._sky._cloud_random
	if Debug.ENABLED and flags.has("cloud-random"):
		_cloud_random = int(flags["cloud-random"])
	RenderingServer.frame_pre_draw.connect(_update)


## skybox_op and frame.c's clouds; angles in the original's units and signs.
## A roll outside 2..0x3FE counts as 0 (car_rot_z_3).
func _update() -> void:
	if not is_instance_valid(_view):
		return  # the global signal outlives its TrackView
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
	var rows := _view.drive_camera.projection_rows()
	var size := _view.get_viewport().get_visible_rect().size
	_sky_material.set_shader_parameter("view_size", size)
	_sky_material.set_shader_parameter("col_px", size.y / 240.0)
	_sky_material.set_shader_parameter("row_px", size.y / 200.0)
	var t := Horizon.tilted(cam_y, heading, pitch, roll, rows)
	for key: String in ["center", "ny", "along_y", "above_x", "horizon", "length", "phase"]:
		_sky_material.set_shader_parameter("t_" + key, t[key])
	if _shaded_ground:
		var view := camera.get_camera_projection() * Projection(camera.global_transform.affine_inverse())
		_sky_material.set_shader_parameter("ground_from_screen", view.inverse())
		_sky_material.set_shader_parameter("ground_eye", camera.global_position)
		_sky_material.set_shader_parameter("ground_stretch", ShapeMesh.horizontal_stretch(camera))
	# frame.c draws clouds only at the highest detail, the only one here
	for node in _cloud_nodes:
		node.visible = false
	var clouds := Horizon.clouds(cam_y, heading, pitch, roll, _cloud_random)
	for i in clouds.size():
		var node := _cloud_nodes[i]
		var mesh := _view.track_meshes.get_mesh(clouds[i].shape, 0)
		if mesh != node.mesh:
			node.mesh = mesh
			# clouds keep their colours under a shading stage
			for k in mesh.get_surface_count() if mesh != null else 0:
				node.set_surface_override_material(k, _view.track_meshes.plain_material(mesh.surface_get_material(k)))
		# turned by the same matrix as its position (the heading cancels)
		var bx := _to_godot(Horizon.level_matrix_apply(_to_godot(Vector3.RIGHT), pitch, roll))
		var by := _to_godot(Horizon.level_matrix_apply(_to_godot(Vector3.UP), pitch, roll))
		var bz := _to_godot(Horizon.level_matrix_apply(_to_godot(Vector3.BACK), pitch, roll))
		var local := Transform3D(Basis(bx, by, bz) * CLOUD_SCALE, _to_godot(clouds[i].pos) * ShapeMesh.SCALE * CLOUD_SCALE)
		node.global_transform = camera.global_transform * local
		node.visible = node.mesh != null


## The ground through `stage`'s code when it asks for it (`ground`).
func set_shading(stage: Dictionary) -> void:
	if _sky_material == null:
		return
	_shaded_ground = stage.get("ground", false)
	var declare := str(stage["code"]) + GROUND_CODE if _shaded_ground else ""
	_sky_material.shader.code = SKY_SHADER % [declare, GROUND_SHADED if _shaded_ground else "grd_col"]
	_sky_material.set_shader_parameter("ground_seat", _view.seat)


func _to_godot(v: Vector3) -> Vector3:
	return Vector3(v.x, v.y, -v.z)
