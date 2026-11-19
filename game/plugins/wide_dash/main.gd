extends StuntsPlugin
## The wide dashboard plugin (a default plugin, res://plugins/wide_dash/; not in the original): in a
## window wider than 4:3 the cockpit dashboard (Dashboard, drawn by the Hud in the middle 4:3) leaves
## the 3D view showing at both sides; this fills them while the dashboard is up. No flags or env vars;
## its options are in user://settings.cfg's [plugin.wide_dash]:
##   method  "Gradient" (default): each row's colour at that edge of the dashboard picture (the
##           opaque pixels among its SAMPLES outermost columns, averaged) fading across the side to
##           `fade`; "Repeat edges": each row's outermost pixel repeated to the window's edge;
##           "Stretch": the whole picture stretched across the window (the Hud's own sprite widened);
##           "Black bars": both sides black beside the dashboard; "Full black bars": both sides black
##           the full height; "Off": the sides left as they are.
##           In Gradient, Repeat edges and Black bars a row whose outermost pixel is see-through stays see-through,
##           so the windscreen runs the window's width.
##   fade    what Gradient fades to at the window's edge: "Darker" (DARKER of the edge colour),
##           "Black", or "Opposite edge" (the same row's colour at the other edge, Darker when that
##           one is see-through).
## The in-race Display Options (Menus.display_options) get "Sides: <method>" and "Fade: <fade>" (greyed
## but in Gradient, and both in a split screen), each pick setting the next choice and the dialog
## staying open on it, the race drawn again with it behind.
## Each picture (race_frame, after the Hud): the view's TrackView found above frame.root, the
## dashboard picture uploaded when it changed (it follows the car, the wheel and the gauges, and any
## plugin's Dashboard), but not while the gear box shows (Dashboard.update's gear_shown: a shift and
## 1.5 s after), which covers edge columns, and one full-window ColorRect on overlay(ORDER) drawing
## the sides in a shader, from the 4:3 area's edges rounded outward to whole window pixels (the
## Hud's sprite leaves a pixel its fractional edge cuts uncovered).
## Nothing is drawn without a dashboard (it is off, the opponent is followed, a replay), in a window
## 4:3 or narrower or in a split screen (TrackView.split, whose halves show the dashboard scaled to
## their width); an option changed takes effect at the next picture.

const ORDER := -100
const SAMPLES := 4
const DARKER := 0.35
const MODES := {"Gradient": 0, "Repeat edges": 1, "Black bars": 2, "Full black bars": 3}
const FADES := {"Darker": 0, "Black": 1, "Opposite edge": 2}
const SHADER := """
shader_type canvas_item;
uniform sampler2D dash : filter_nearest;
uniform sampler2D palette : filter_nearest;
uniform vec4 rect;
uniform vec2 size;
uniform int mode;
uniform int fade;
uniform int samples;
uniform float darker;

vec4 at(int col, int row) {
	vec4 t = texelFetch(dash, ivec2(col, row), 0);
	int index = int(floor(t.r * 255.0 + 0.5));
	return vec4(texelFetch(palette, ivec2(index, 0), 0).rgb, t.a);
}

vec4 edge(int side, int row) {
	int col = side == 0 ? 0 : 319;
	int dir = side == 0 ? 1 : -1;
	vec4 first = at(col, row);
	if (first.a < 0.5) {
		return vec4(0.0);
	}
	vec3 sum = first.rgb;
	float n = 1.0;
	for (int i = 1; i < samples; i++) {
		vec4 c = at(col + i * dir, row);
		if (c.a >= 0.5) {
			sum += c.rgb;
			n += 1.0;
		}
	}
	return vec4(sum / n, 1.0);
}

void fragment() {
	vec2 p = UV * size;
	bool left = p.x < ceil(rect.x);
	bool right = p.x >= floor(rect.x + rect.z);
	int row = clamp(int(p.y / rect.w * 200.0), 0, 199);
	int side = left ? 0 : 1;
	if (!left && !right) {
		COLOR = vec4(0.0);
	} else if (mode == 3) {
		COLOR = vec4(0.0, 0.0, 0.0, 1.0);
	} else if (mode == 2) {
		COLOR = vec4(0.0, 0.0, 0.0, at(left ? 0 : 319, row).a < 0.5 ? 0.0 : 1.0);
	} else if (mode == 1) {
		vec4 c = at(left ? 0 : 319, row);
		COLOR = c.a < 0.5 ? vec4(0.0) : vec4(c.rgb, 1.0);
	} else {
		vec4 base = edge(side, row);
		if (base.a < 0.5) {
			COLOR = vec4(0.0);
		} else {
			float width = left ? rect.x : size.x - rect.x - rect.z;
			float t = clamp((left ? rect.x - p.x : p.x - rect.x - rect.z) / width, 0.0, 1.0);
			vec3 target = base.rgb * darker;
			if (fade == 1) {
				target = vec3(0.0);
			} else if (fade == 2) {
				vec4 other = edge(1 - side, row);
				if (other.a >= 0.5) {
					target = other.rgb;
				}
			}
			COLOR = vec4(mix(base.rgb, target, t), 1.0);
		}
	}
}
"""

## The view's sides.
class Sides:
	extends RefCounted
	var view_id := 0
	var rect: ColorRect
	var material: ShaderMaterial
	var image: Image
	var texture: ImageTexture


var _sides: Array[Sides] = [Sides.new()]
var _menus: Menus


func _menus_ready(menus: Menus) -> void:
	_menus = menus
	menus.add_display_option({"id": "wide_dash.method", "label": func() -> String: return "Sides: %s" % get_option("method"),
		"greyed": _split_race,
		"stay": true, "run": func(_panel: ReplayPanel, _config: Dictionary) -> void: _cycle("method")})
	menus.add_display_option({"id": "wide_dash.fade", "label": func() -> String: return "Fade: %s" % get_option("fade"),
		"greyed": func() -> bool: return _split_race() or str(get_option("method")) != "Gradient",
		"stay": true, "run": func(_panel: ReplayPanel, _config: Dictionary) -> void: _cycle("fade")})


## Option `key` set to its next choice (after the last, the first).
func _cycle(key: String) -> void:
	var choices: Array = info.option_spec(key).get("choices", [])
	if choices.is_empty():
		return
	set_option(key, choices[(choices.find(str(get_option(key))) + 1) % choices.size()])


## The race the menus show is drawn split (TrackView.split): no sides.
func _split_race() -> bool:
	return _menus != null and is_instance_valid(_menus.race_view) and _menus.race_view.split != ""


func _plugin_unloading() -> void:
	_menus = null
	for s in _sides:
		_drop(s)


func _race_frame(frame: Dictionary) -> void:
	_draw(_sides[0], frame)


func _draw(s: Sides, frame: Dictionary) -> void:
	var view := _track_view(frame["root"])
	var id := view.get_instance_id() if view != null else 0
	if id != s.view_id:
		_drop(s)
		s.view_id = id
	var method := str(get_option("method"))
	var shown: bool = frame["dashboard"] and view != null and view.dashboard != null and view.dashboard.image != null and view.split == ""
	var size := view.get_viewport().get_visible_rect().size if view != null else Vector2.ZERO
	var rect := ViewRegistry.original_rect(size)
	if not shown or rect.position.x < 0.5 or not MODES.has(method):
		if is_instance_valid(s.rect):
			s.rect.visible = false
		if shown and method == "Stretch":
			_stretch(view, size, rect)
		return
	if not is_instance_valid(s.rect):
		_build(s, frame, view)
	var gear_shown := view.sim != null and (view.sim.changing_gear or view.sim.gear_timer != 0)
	if s.image != view.dashboard.image and (s.texture == null or not gear_shown):
		s.image = view.dashboard.image
		if s.texture == null:
			s.texture = ImageTexture.create_from_image(s.image)
			s.material.set_shader_parameter("dash", s.texture)
		else:
			s.texture.update(s.image)
	s.material.set_shader_parameter("rect", Vector4(rect.position.x, rect.position.y, rect.size.x, rect.size.y))
	s.material.set_shader_parameter("size", size)
	s.material.set_shader_parameter("mode", MODES[method])
	s.material.set_shader_parameter("fade", FADES.get(str(get_option("fade")), 0))
	s.rect.visible = true


## The race's TrackView: the parent of its plugin nodes (PluginViews.root).
static func _track_view(node: Node) -> TrackView:
	while node != null and not (node is TrackView):
		node = node.get_parent()
	return node as TrackView


## The ColorRect and its shader on this view's overlay, with the race's palette.
func _build(s: Sides, frame: Dictionary, view: TrackView) -> void:
	var shader := Shader.new()
	shader.code = SHADER
	var palette := Image.create(256, 1, false, Image.FORMAT_RGBA8)
	for i in 256:
		palette.set_pixel(i, 0, view.data.palette[i])
	s.material = ShaderMaterial.new()
	s.material.shader = shader
	s.material.set_shader_parameter("palette", ImageTexture.create_from_image(palette))
	s.material.set_shader_parameter("samples", SAMPLES)
	s.material.set_shader_parameter("darker", DARKER)
	s.rect = ColorRect.new()
	s.rect.set_anchors_preset(Control.PRESET_FULL_RECT)
	s.rect.mouse_filter = Control.MOUSE_FILTER_IGNORE
	s.rect.material = s.material
	(frame["overlay"] as Callable).call(ORDER).add_child(s.rect)
	s.image = null
	s.texture = null


## Stretch: the Hud's dashboard sprite across the whole window (the Hud puts it back in the middle
## 4:3 at its next update, before this runs again).
func _stretch(view: TrackView, size: Vector2, rect: Rect2) -> void:
	var sprite: TextureRect = view.hud.dash_sprite() if view.hud != null else null
	if sprite != null:
		sprite.position = Vector2.ZERO
		sprite.size = Vector2(size.x, rect.size.y)


static func _drop(s: Sides) -> void:
	if is_instance_valid(s.rect):
		s.rect.queue_free()
	s.rect = null
	s.material = null
	s.image = null
	s.texture = null
	s.view_id = 0
