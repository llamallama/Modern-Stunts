class_name SkyView
extends RefCounted
## The horizon (skybox_op), drawn behind the scene at any tilt as Chocolate
## does, and frame.c's 8 clouds.

## Clouds drawn this many times as far and as big, inside the far plane.
const CLOUD_SCALE := 9.0

var _view: TrackView
var _horizon: Horizon
var _sky_material: ShaderMaterial
## With a `ground` stage or surface: the quad that shades the bare ground.
var _ground_quad: MeshInstance3D
var _ground_material: ShaderMaterial
var _cloud_nodes: Array[MeshInstance3D] = []
## The ground quad draws (ViewRegistry.shading or track_surface has `ground`).
var _shaded_ground := false
## The sky draws through a surface's `sky`.
var _shaded_sky := false
## run_game_random: get_kevinrandom() << 3 at race start turns the clouds.
var _cloud_random := 0


func _init(view: TrackView) -> void:
	_view = view


## DEVIATION (Chocolate's Horizon.tilted): per 320x200 pixel, the height above
## the line picks sky, ground or a strip row; the 4:3 picture sits centred.
const HORIZON_CODE := """
uniform vec2 view_size = vec2(1920.0, 1080.0);
uniform float col_px = 1.0;
uniform float row_px = 1.0;
uniform vec2 t_center = vec2(160.0, 100.0);
uniform float t_ny = 1.0;
uniform float t_above_x = 0.0;
uniform float t_horizon = 0.0;
vec2 horizon_offset(vec2 px) {
	return vec2(160.0 + (px.x - view_size.x * 0.5) / col_px, px.y / row_px) - t_center;
}
float horizon_above(vec2 r) {
	return t_horizon - t_ny * r.y + t_above_x * r.x;
}
"""

## A screen point's ray from the camera, through the pixel `px`; the sky and
## the ground share it. `ground_ray` turns a screen point into its ray, and
## `ground_stretch` stretches x.
const RAY_CODE := """
uniform mat3 ground_ray;
uniform float ground_stretch = 1.0;
vec3 screen_ray(vec2 px) {
	vec2 ndc = vec2((px.x / view_size.x * 2.0 - 1.0) / ground_stretch, 1.0 - px.y / view_size.y * 2.0);
	return ground_ray * vec3(ndc, 1.0);
}
"""

## The ground's colour at the point on height 0 along `ray`, through SHADE.
const GROUND_CODE := RAY_CODE + """
uniform vec3 ground_eye;
vec3 ground_colour(vec3 ray, vec3 colour) {
	if (ray.y >= 0.0)
		return colour;
	vec3 eye = ray * (-ground_eye.y / ray.y);
	vec3 world = ground_eye + eye;
	vec3 facing = vec3(0.0, 1.0, 0.0);
SHADE
	return colour;
}
"""

## The sky's colour at a pixel, through a surface's `sky_shade`, which gets
## the flat colour and the unit ray (y up); SKY is that GLSL.
const SKY_CODE := RAY_CODE + """
SKY
vec3 sky_colour(vec2 px, vec3 colour) {
	return sky_shade(colour, normalize(screen_ray(px)));
}
"""

## A track surface's colour at `world` on the flat ground, whose normal is
## `facing`, seen along `eye`.
const GROUND_SURFACE := "colour = surface_shade(colour, %d, PART_TERRAIN, world, facing, eye);" % MaterialColors.GROUND

## The ground pixels no drawing covers, last of the opaque drawings, so the
## depth test skips the covered ones before the stage or surface runs.
const GROUND_QUAD_SHADER := """
shader_type spatial;
render_mode unshaded, cull_disabled, depth_draw_never, shadows_disabled;
uniform vec4 grd_col;
varying vec3 ground_view;
%s
void vertex() {
	// the quad hangs from the horizon line, `up` its upward way on the screen,
	// and reaches past the view's other edges, so no sky pixel runs this
	vec2 rise = vec2(t_above_x / col_px, -t_ny / row_px);
	vec2 up = normalize(rise);
	vec2 middle = view_size * 0.5;
	float reach = length(view_size);
	float line = clamp(-horizon_above(horizon_offset(middle)) / length(rise), -reach, reach);
	vec2 px = middle + up * (line + (VERTEX.y - 1.0) * reach) + vec2(-up.y, up.x) * VERTEX.x * reach;
	ground_view = screen_ray(px);
	// the Compatibility renderer's y runs down the screen, as px's does, and
	// depth 0 is its far plane, which passes only where nothing was drawn
	POSITION = vec4(px / view_size * 2.0 - 1.0, -1.0, 1.0);
}
void fragment() {
	ALBEDO = ground_colour(ground_view, grd_col.rgb);
}
"""

const SKY_SHADER := """
shader_type canvas_item;
uniform sampler2D pano : filter_nearest, repeat_disable;
uniform vec4 sky_col;
uniform vec4 grd_col;
uniform int pano_h = 1;
uniform int pano_scale = 1;
uniform float t_along_y = 0.0;
uniform float t_length = 1.0;
uniform float t_phase = 0.0;
%s
void fragment() {
	vec2 px = FRAGCOORD.xy;
	vec2 r = horizon_offset(px);
	float above = horizon_above(r);
	vec4 c = above > 0.0 ? sky_col : grd_col;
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
	_sky_material = ShaderMaterial.new()
	_sky_material.shader = _sky_shader("")
	_sky_material.set_shader_parameter("sky_col", _view.meshes.material_color(MaterialColors.SKY))
	_sky_material.set_shader_parameter("grd_col", _view.meshes.material_color(MaterialColors.GROUND))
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
	_view.scenery.decals.ground_material.set_shader_parameter("horizon_known", true)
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
	var pixel := ViewRegistry.original_pixel(size)
	var t := Horizon.tilted(cam_y, heading, pitch, roll, rows)
	# plugins' ground decals end at the same horizon line (TrackDecals)
	var materials: Array[ShaderMaterial] = [_sky_material, _view.scenery.decals.ground_material]
	if _shaded_ground:
		materials.append(_ground_material)
	for material in materials:
		material.set_shader_parameter("view_size", size)
		material.set_shader_parameter("col_px", pixel.x)
		material.set_shader_parameter("row_px", pixel.y)
		for key: String in ["center", "ny", "above_x", "horizon"]:
			material.set_shader_parameter("t_" + key, t[key])
	for key: String in ["along_y", "length", "phase"]:
		_sky_material.set_shader_parameter("t_" + key, t[key])
	var ray := _screen_ray(camera)
	var stretch := ShapeMesh.horizontal_stretch(camera)
	if _shaded_sky:
		_sky_material.set_shader_parameter("ground_ray", ray)
		_sky_material.set_shader_parameter("ground_stretch", stretch)
	if _shaded_ground:
		_ground_material.set_shader_parameter("ground_ray", ray)
		_ground_material.set_shader_parameter("ground_eye", camera.global_position)
		_ground_material.set_shader_parameter("ground_stretch", stretch)
	# frame.c draws clouds only at the highest detail, the only one here
	for node in _cloud_nodes:
		node.visible = false
	var clouds := Horizon.clouds(cam_y, heading, pitch, roll, _cloud_random)
	# turned by the same matrix as its position (the heading cancels)
	var bx := ShapeMesh.flip_z(Horizon.level_matrix_apply(ShapeMesh.flip_z(Vector3.RIGHT), pitch, roll))
	var by := ShapeMesh.flip_z(Horizon.level_matrix_apply(ShapeMesh.flip_z(Vector3.UP), pitch, roll))
	var bz := ShapeMesh.flip_z(Horizon.level_matrix_apply(ShapeMesh.flip_z(Vector3.BACK), pitch, roll))
	var cloud_basis := Basis(bx, by, bz) * CLOUD_SCALE
	for i in clouds.size():
		var node := _cloud_nodes[i]
		var mesh := _view.track_meshes.get_mesh(clouds[i].shape, 0)
		if mesh != node.mesh:
			node.mesh = mesh
			# clouds keep their colours under a shading stage
			for k in mesh.get_surface_count() if mesh != null else 0:
				node.set_surface_override_material(k, _view.track_meshes.plain_material(mesh.surface_get_material(k)))
		var local := Transform3D(cloud_basis, ShapeMesh.flip_z(clouds[i].pos) * ShapeMesh.SCALE * CLOUD_SCALE)
		node.global_transform = camera.global_transform * local
		node.visible = node.mesh != null


## A screen point (x, y, 1), from -1 to 1, to its ray from the camera. The far
## plane stays out of it: its rounding would make the ground's texture swim.
static func _screen_ray(camera: Camera3D) -> Basis:
	var lens := camera.get_camera_projection()
	var middle := Vector3(lens.z.x / lens.x.x, lens.z.y / lens.y.y, -1.0)
	return camera.global_basis * Basis(Vector3(1.0 / lens.x.x, 0.0, 0.0), Vector3(0.0, 1.0 / lens.y.y, 0.0), middle)


## The sky's shader: flat, or where it draws the sky's colour through `sky`.
static func _sky_shader(sky: String) -> Shader:
	var shader := Shader.new()
	if sky.is_empty():
		shader.code = SKY_SHADER % HORIZON_CODE
	else:
		var code := SKY_SHADER % (HORIZON_CODE + SKY_CODE.replace("SKY", sky))
		shader.code = code.replace("above > 0.0 ? sky_col :", "above > 0.0 ? vec4(sky_colour(px, sky_col.rgb), 1.0) :")
	return shader


## The GLSL that shades `colour` on the ground: `stage`'s, then `surface`'s;
## {} for one that leaves the ground alone (DrawingShading.on_ground).
static func ground_shade(stage: Dictionary, surface: Dictionary) -> String:
	var shade := PackedStringArray()
	if not stage.is_empty():
		if stage.get("material", false):
			shade.append("\tcolour = stage_shade(colour, world, facing, %d, eye);" % MaterialColors.GROUND)
		else:
			shade.append("\tcolour = stage_shade(colour, world, facing);")
	if not surface.is_empty():
		shade.append("\t" + GROUND_SURFACE)
	return "\n".join(shade)


## The sky through `surface`'s `sky`, and the ground through `stage`'s code,
## then `surface`'s, each when it asks for it (`ground`).
func set_shading(stage: Dictionary, surface: Dictionary) -> void:
	if _sky_material == null:
		return
	var sky: String = surface.get("sky", "")
	_shaded_sky = not sky.is_empty()
	_sky_material.shader = _sky_shader(sky)
	var ground_stage := DrawingShading.on_ground(stage)
	var ground_surface := DrawingShading.on_ground(surface)
	_shaded_ground = not (ground_stage.is_empty() and ground_surface.is_empty())
	if not _shaded_ground:
		if _ground_quad != null:
			_ground_quad.visible = false
		return
	if _ground_quad == null:
		_build_ground_quad()
	var declared := DrawingShading.declare(ground_stage, _view.seat, ground_surface)
	var code := HORIZON_CODE + declared + GROUND_CODE.replace("SHADE", ground_shade(ground_stage, ground_surface))
	var shader := Shader.new()
	shader.code = GROUND_QUAD_SHADER % code
	_ground_material.shader = shader
	_ground_quad.visible = true


## On layer 1 only, so the plugins' depth cameras never draw it; opaque, so
## that screen-reading shaders see it; never culled; before ground decals.
func _build_ground_quad() -> void:
	_ground_material = ShaderMaterial.new()
	_ground_material.render_priority = Material.RENDER_PRIORITY_MAX - 1
	_ground_material.set_shader_parameter("grd_col", _view.meshes.material_color(MaterialColors.GROUND))
	var quad := QuadMesh.new()
	quad.size = Vector2(2.0, 2.0)
	_ground_quad = MeshInstance3D.new()
	_ground_quad.mesh = quad
	_ground_quad.material_override = _ground_material
	_ground_quad.layers = ViewRegistry.layer_bit(1)
	_view.add_child(_ground_quad)
	RenderingServer.instance_set_ignore_culling(_ground_quad.get_instance(), true)
