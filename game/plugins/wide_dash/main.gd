extends StuntsPlugin
## Wide dashboard plugin: fills the sides a 4:3 cockpit dashboard leaves in a
## wider window, per seat view (options method, fade); off without a dashboard.

const ORDER := -100
const SAMPLES := 4
const DARKER := 0.35
const MODES := {"Gradient": 0, "Repeat edges": 1, "Black bars": 2, "Full black bars": 3}
const PARAMS := [&"rect", &"size", &"mode", &"fade"]
const FADES := {"Darker": 0, "Black": 1, "Opposite edge": 2}
## Gradient: each row's edge colour (opaque pixels of its SAMPLES outer columns)
## fades to `fade`; a see-through edge pixel leaves its row see-through.
const SHADER_BODY := """uniform sampler2D dash : filter_nearest;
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
	} else if (mode == MODE_FULL_BLACK_BARS) {
		COLOR = vec4(0.0, 0.0, 0.0, 1.0);
	} else if (mode == MODE_BLACK_BARS) {
		COLOR = vec4(0.0, 0.0, 0.0, at(left ? 0 : 319, row).a < 0.5 ? 0.0 : 1.0);
	} else if (mode == MODE_REPEAT_EDGES) {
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
			if (fade == FADE_BLACK) {
				target = vec3(0.0);
			} else if (fade == FADE_OPPOSITE_EDGE) {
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

## One view's sides (seat 0, or 1 a split screen's second player's).
class Sides:
	extends RefCounted
	var view_id := 0
	var rect: ColorRect
	var material: ShaderMaterial
	var image: Image
	var texture: ImageTexture
	## The last rect, size, mode and fade sent to the material.
	var params := []


var _sides: Array[Sides] = [Sides.new(), Sides.new()]


func _menus_ready(menus: Menus) -> void:
	menus.add_display_option({"id": "wide_dash.method", "label": func() -> String: return "Sides: %s" % get_option("method"),
		"stay": true, "run": func(_panel: ReplayPanel, _config: Dictionary) -> void: _cycle("method")})
	menus.add_display_option({"id": "wide_dash.fade", "label": func() -> String: return "Fade: %s" % get_option("fade"),
		"greyed": func() -> bool: return str(get_option("method")) != "Gradient",
		"stay": true, "run": func(_panel: ReplayPanel, _config: Dictionary) -> void: _cycle("fade")})


func _cycle(key: String) -> void:
	var choices: Array = info.option_spec(key).get("choices", [])
	if choices.is_empty():
		return
	set_option(key, choices[(choices.find(str(get_option(key))) + 1) % choices.size()])


func _plugin_unloading() -> void:
	for s in _sides:
		_drop(s)


func _race_frame(frame: Dictionary) -> void:
	_draw(_sides[0], frame)


func _seat_frame(frame: Dictionary) -> void:
	_draw(_sides[1], frame)


func _draw(s: Sides, frame: Dictionary) -> void:
	var view := _track_view(frame["root"])
	var id := view.get_instance_id() if view != null else 0
	if id != s.view_id:
		_drop(s)
		s.view_id = id
	var method := str(get_option("method"))
	var shown: bool = frame["dashboard"] and view != null and view.dashboard != null and view.dashboard.image != null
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
	# The gear box covers edge columns: keep the last picture while it shows.
	var gear_shown := view.sim != null and (view.sim.changing_gear or view.sim.gear_timer != 0)
	if s.image != view.dashboard.image and (s.texture == null or not gear_shown):
		s.image = view.dashboard.image
		if s.texture == null:
			s.texture = ImageTexture.create_from_image(s.image)
			s.material.set_shader_parameter("dash", s.texture)
		else:
			s.texture.update(s.image)
	var params := [Vector4(rect.position.x, rect.position.y, rect.size.x, rect.size.y), size,
		MODES[method], FADES.get(str(get_option("fade")), 0)]
	if params != s.params:
		for i in PARAMS.size():
			s.material.set_shader_parameter(PARAMS[i], params[i])
		s.params = params
	s.rect.visible = true


## The TrackView above frame.root (PluginViews.root).
static func _track_view(node: Node) -> TrackView:
	while node != null and not (node is TrackView):
		node = node.get_parent()
	return node as TrackView


## The shader's names for the numbers in MODES and FADES.
static func _constants() -> String:
	var code := ""
	for table: Dictionary in [MODES, FADES]:
		var prefix := "MODE_" if table == MODES else "FADE_"
		for label: String in table:
			code += "const int %s%s = %d;\n" % [prefix, label.to_upper().replace(" ", "_"), table[label]]
	return code


func _build(s: Sides, frame: Dictionary, view: TrackView) -> void:
	var shader := Shader.new()
	shader.code = "\nshader_type canvas_item;\n" + _constants() + SHADER_BODY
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
	s.params = []


## The Hud's dashboard sprite widened to the window; the Hud recentres it each
## update, before this runs again.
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
	s.params = []
	s.view_id = 0
