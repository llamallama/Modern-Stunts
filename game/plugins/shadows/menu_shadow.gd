extends RefCounted
## The car menu's shadows: the turning car's map, and the turntable under it,
## a plane at the car's lowest point, darkened in the menu's own picture.

## The turntable: each pixel's point on the plane, shadowed when the car's
## map says so; then the picture behind takes its shadow colour.
const OVERLAY := """
shader_type canvas_item;
uniform sampler2D behind : hint_screen_texture, filter_nearest;
uniform sampler2D palette : filter_nearest;
uniform mat4 from_screen;
uniform vec3 eye;
uniform float stretch = 1.0;
uniform float base;
#define STAGE_SEAT %d
%s
// the palette colour nearest to the colour times SHADE: the picture behind
// may hold colours the table lacks (a plugin's sharper pictures)
vec3 nearest_shadow(vec3 colour) {
	vec3 target = colour * %s;
	vec3 best = texelFetch(palette, ivec2(0, 0), 0).rgb;
	for (int i = 1; i < 256; i++) {
		vec3 p = texelFetch(palette, ivec2(i, 0), 0).rgb;
		if (dot(p - target, p - target) < dot(best - target, best - target))
			best = p;
	}
	return best;
}
void fragment() {
	vec2 ndc = vec2((UV.x * 2.0 - 1.0) / stretch, 1.0 - UV.y * 2.0);
	vec4 far = from_screen * vec4(ndc, 1.0, 1.0);
	vec3 ray = far.xyz / far.w - eye;
	if (ray.y >= 0.0)
		discard;
	vec3 world = eye + ray * ((base - eye.y) / ray.y);
	if (!in_shadow(world, vec3(0.0, 1.0, 0.0)))
		discard;
	COLOR = vec4(nearest_shadow(texture(behind, SCREEN_UV).rgb), 1.0);
}
"""

var _stage: GDScript
var _map: RefCounted
var _overlay: ColorRect


func _init(stage: GDScript, shadow_map: GDScript, frame: Dictionary, palette: PackedColorArray) -> void:
	_stage = stage
	var seat: int = frame["seat"]
	var camera: Camera3D = frame["camera"]
	_map = shadow_map.new(_stage.car_name(seat, 0), frame["root"], camera.get_world_3d(), ViewRegistry.LAYER_CAR)
	var shader := Shader.new()
	shader.code = OVERLAY % [seat, _stage.code(), str(_stage.SHADE)]
	var material := ShaderMaterial.new()
	material.shader = shader
	var image := Image.create(palette.size(), 1, false, Image.FORMAT_RGBAF)
	for i in palette.size():
		image.set_pixel(i, 0, palette[i])
	material.set_shader_parameter("palette", ImageTexture.create_from_image(image))
	_overlay = ColorRect.new()
	_overlay.material = material
	_overlay.mouse_filter = Control.MOUSE_FILTER_IGNORE
	_overlay.set_anchors_preset(Control.PRESET_FULL_RECT)
	(frame["overlay"] as Control).add_child(_overlay)


func update(frame: Dictionary) -> void:
	var camera: Camera3D = frame["camera"]
	var car: Node3D = frame["car"]
	var corners := PackedVector3Array()
	_map.box_corners(car, corners)
	if corners.is_empty():
		_map.hide()
		return
	var base := INF
	for p in corners:
		base = minf(base, p.y)
	var depth: Vector2 = _map.sun_span(corners, _stage.to_sun())
	depth += Vector2(-_map.DEPTH_MARGIN, _map.DEPTH_MARGIN)
	RenderingServer.global_shader_parameter_set(_stage.depth_name(frame["seat"]), Vector2(depth.x, depth.y - depth.x))
	_map.fit([car], camera, _stage.sun_axes())
	var material: ShaderMaterial = _overlay.material
	var view := camera.get_camera_projection() * Projection(camera.global_transform.affine_inverse())
	material.set_shader_parameter("from_screen", view.inverse())
	material.set_shader_parameter("eye", camera.global_position)
	material.set_shader_parameter("stretch", ShapeMesh.horizontal_stretch(camera))
	material.set_shader_parameter("base", base)


func free_nodes() -> void:
	_map.free_map()
	if is_instance_valid(_overlay):
		_overlay.queue_free()
