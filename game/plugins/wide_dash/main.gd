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
	## The frame root the sides were made for; a new root is a new view.
	var root: Node
	var rect: ColorRect
	var material: ShaderMaterial
	## The dashboard picture's bytes last uploaded to the texture.
	var pixels := PackedByteArray()
	var texture: ImageTexture
	## The last rect, size, mode and fade sent to the material.
	var params := []


var _sides: Array[Sides] = [Sides.new(), Sides.new()]
## True while this plugin places the dashboard picture.
var _holds_place := false


func _menus_ready(menus: MenusApi) -> void:
	menus.add_entry("display", "wide_dash.method", {"label": func() -> String: return "Sides: %s" % settings.value("method"),
		"stay": true, "run": func(_menu: Object) -> void: _cycle("method")})
	menus.add_entry("display", "wide_dash.fade", {"label": func() -> String: return "Fade: %s" % settings.value("fade"),
		"greyed": func() -> bool: return str(settings.value("method")) != "Gradient",
		"stay": true, "run": func(_menu: Object) -> void: _cycle("fade")})


func _cycle(key: String) -> void:
	var choices: Array = settings.spec_of(key).get("choices", [])
	if choices.is_empty():
		return
	settings.set_value(key, choices[(choices.find(str(settings.value(key))) + 1) % choices.size()])


func _plugin_loaded() -> void:
	if not _wide_screen_here():
		log_info("every screen is 4:3 or narrower")
		fail("narrow")
		return
	_place_dashboard()


## False when every screen is 4:3 or narrower, where a full-screen view has
## no sides; true without screens to ask (headless).
static func _wide_screen_here() -> bool:
	var count := DisplayServer.get_screen_count()
	for screen in count:
		var size := DisplayServer.screen_get_size(screen)
		if size.x * 3 > size.y * 4:
			return true
	return count == 0


func _setting_changed(key: String, _value: Variant) -> void:
	if key == "method":
		_place_dashboard()


func _place_dashboard() -> void:
	if settings.value("method") == "Stretch":
		_holds_place = views.set_dashboard_place(_stretched)
	elif _holds_place:
		_holds_place = not views.set_dashboard_place(Callable())


func _plugin_unloading() -> void:
	for s in _sides:
		_drop(s)


func _race_frame(frame: Dictionary) -> void:
	_draw(_sides[0], frame)


func _seat_frame(frame: Dictionary) -> void:
	_draw(_sides[1], frame)


func _draw(s: Sides, frame: Dictionary) -> void:
	var root: Node = frame["root"]
	if root != s.root:
		_drop(s)
		s.root = root
	var method := str(settings.value("method"))
	var picture: Image = frame["dashboard_picture"]
	var shown: bool = frame["dashboard"] and picture != null
	var size := root.get_viewport().get_visible_rect().size
	var rect := ViewRegistry.original_rect(size)
	if not shown or rect.position.x < 0.5 or not MODES.has(method):
		if is_instance_valid(s.rect):
			s.rect.visible = false
		return
	if not is_instance_valid(s.rect):
		_build(s, frame)
	# The gear box covers edge columns: keep the last picture while it shows.
	var pixels := picture.get_data()
	if pixels != s.pixels and (s.texture == null or not frame["gear_box"]):
		s.pixels = pixels
		if s.texture == null:
			s.texture = ImageTexture.create_from_image(picture)
			s.material.set_shader_parameter("dash", s.texture)
		else:
			s.texture.update(picture)
	var params := [Vector4(rect.position.x, rect.position.y, rect.size.x, rect.size.y), size,
		MODES[method], FADES.get(str(settings.value("fade")), 0)]
	if params != s.params:
		for i in PARAMS.size():
			s.material.set_shader_parameter(PARAMS[i], params[i])
		s.params = params
	s.rect.visible = true


## The shader's names for the numbers in MODES and FADES.
static func _constants() -> String:
	var code := ""
	for table: Dictionary in [MODES, FADES]:
		var prefix := "MODE_" if table == MODES else "FADE_"
		for label: String in table:
			code += "const int %s%s = %d;\n" % [prefix, label.to_upper().replace(" ", "_"), table[label]]
	return code


func _build(s: Sides, frame: Dictionary) -> void:
	var shader := Shader.new()
	shader.code = "\nshader_type canvas_item;\n" + _constants() + SHADER_BODY
	var palette := Image.create(256, 1, false, Image.FORMAT_RGBA8)
	for i in 256:
		palette.set_pixel(i, 0, frame["palette"][i])
	s.material = ShaderMaterial.new()
	s.material.shader = shader
	s.material.set_shader_parameter("palette", ImageTexture.create_from_image(palette))
	s.material.set_shader_parameter("samples", SAMPLES)
	s.material.set_shader_parameter("darker", DARKER)
	s.rect = ColorRect.new()
	s.rect.set_anchors_preset(Control.PRESET_FULL_RECT)
	s.rect.mouse_filter = Control.MOUSE_FILTER_IGNORE
	s.rect.material = s.material
	views.add_overlay(frame, s.rect, ORDER)
	s.pixels = PackedByteArray()
	s.texture = null
	s.params = []


## The dashboard picture widened to the view, at the original's height.
func _stretched(size: Vector2) -> Rect2:
	return Rect2(0.0, 0.0, size.x, ViewRegistry.original_rect(size).size.y)


static func _drop(s: Sides) -> void:
	if is_instance_valid(s.rect):
		s.rect.queue_free()
	s.rect = null
	s.material = null
	s.pixels = PackedByteArray()
	s.texture = null
	s.params = []
	s.root = null
