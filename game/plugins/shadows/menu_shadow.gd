extends RefCounted
## The car menu's shadows: the turning car's map, and the turntable under it,
## a plane at the car's lowest point, darkened in the menu's own picture.

## The turntable: each pixel's point on the plane, shadowed when the car's
## map says so; then the picture behind takes its shadow colour.
const OVERLAY := """
shader_type canvas_item;
uniform sampler2D behind : hint_screen_texture, filter_nearest;
uniform sampler2D palette : filter_nearest;
uniform sampler2D palette_lab : filter_nearest;
uniform mat4 from_screen;
uniform vec3 camera_at;
uniform float stretch = 1.0;
uniform float base;
#define STAGE_SEAT %d
%s
// stage.gd's lab for one colour; a shader cannot call it, so edit both
vec3 lab(vec3 rgb) {
	vec3 lin = mix(rgb / 12.92, pow((rgb + 0.055) / 1.055, vec3(2.4)), step(0.04045, rgb));
	vec3 xyz = vec3(dot(lin, vec3(0.4124, 0.3576, 0.1805)) / 0.95047,
		dot(lin, vec3(0.2126, 0.7152, 0.0722)),
		dot(lin, vec3(0.0193, 0.1192, 0.9505)) / 1.08883);
	vec3 f = mix(7.787 * xyz + 16.0 / 116.0, pow(xyz, vec3(1.0 / 3.0)), step(0.008856, xyz));
	return vec3(116.0 * f.y - 16.0, 500.0 * (f.x - f.y), 200.0 * (f.y - f.z));
}
// the palette colour nearest (in CIELAB) to the colour times SHADE: the
// picture behind may hold colours the table lacks (sharper pictures)
vec3 nearest_shadow(vec3 colour) {
	vec3 target = lab(colour * %s);
	int best = 0;
	float best_distance = 1e30;
	for (int i = 0; i < 256; i++) {
		vec3 d = texelFetch(palette_lab, ivec2(i, 0), 0).rgb - target;
		if (dot(d, d) < best_distance) {
			best_distance = dot(d, d);
			best = i;
		}
	}
	return texelFetch(palette, ivec2(best, 0), 0).rgb;
}
void fragment() {
	vec2 ndc = vec2((UV.x * 2.0 - 1.0) / stretch, 1.0 - UV.y * 2.0);
	vec4 far = from_screen * vec4(ndc, 1.0, 1.0);
	vec3 ray = far.xyz / far.w - camera_at;
	if (ray.y >= 0.0)
		discard;
	vec3 world = camera_at + ray * ((base - camera_at.y) / ray.y);
	if (!in_shadow(world, vec3(0.0, 1.0, 0.0)))
		discard;
	COLOR = vec4(nearest_shadow(texture(behind, SCREEN_UV).rgb), 1.0);
}
"""

var _stage: GDScript
var _views: StuntsPlugin.ViewsApi
var _map: RefCounted
var _overlay: ColorRect
## False when the view refused the map or the overlay.
var placed := false


func _init(stage: GDScript, shadow_map: GDScript, views: StuntsPlugin.ViewsApi, frame: Dictionary, palette_tex: Texture2D, palette_lab: Texture2D) -> void:
	_stage = stage
	_views = views
	var seat: int = frame["seat"]
	_map = shadow_map.new(_stage.car_name(seat, 0), views, frame, ViewRegistry.LAYER_CAR)
	if not _map.placed:
		return
	var shader := Shader.new()
	shader.code = overlay_code(_stage, seat)
	var material := ShaderMaterial.new()
	material.shader = shader
	material.set_shader_parameter("palette", palette_tex)
	material.set_shader_parameter("palette_lab", palette_lab)
	_overlay = ColorRect.new()
	_overlay.material = material
	_overlay.mouse_filter = Control.MOUSE_FILTER_IGNORE
	_overlay.set_anchors_preset(Control.PRESET_FULL_RECT)
	placed = views.add_overlay(frame, _overlay)
	if not placed:
		_overlay.free()


## The overlay's shader for the view of `seat`. It reads only `stage`'s
## in_shadow, which has no track in the car menu.
static func overlay_code(stage: GDScript, seat: int) -> String:
	return OVERLAY % [seat, stage.code(true), str(stage.SHADE)]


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
	_views.set_shader_global(_stage.depth_name(frame["seat"]), Vector2(depth.x, depth.y - depth.x))
	_map.fit([car], corners, camera, _stage.sun_axes())
	var material: ShaderMaterial = _overlay.material
	var view := camera.get_camera_projection() * Projection(camera.global_transform.affine_inverse())
	material.set_shader_parameter("from_screen", view.inverse())
	material.set_shader_parameter("camera_at", camera.global_position)
	material.set_shader_parameter("stretch", ShapeMesh.horizontal_stretch(camera))
	material.set_shader_parameter("base", base)


func free_nodes() -> void:
	_map.free_map()
	if is_instance_valid(_overlay):
		_overlay.queue_free()
