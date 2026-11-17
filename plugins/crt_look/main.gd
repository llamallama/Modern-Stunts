extends StuntsPlugin
## A post-process pass (game.views.add_pass): one canvas_item shader over the final picture (the
## race, its overlays and the menus, or only one of them: the "Where" setting, the pass's scope) that
## bends it as a curved screen, darkens the gap between the original's rows into scanlines (the
## uniforms ViewRegistry gives every pass: original_size's 200 rows, each window_scale.y window
## pixels tall, from original_rect's top, so they sit on the original's rows at any window size;
## with a faint RGB shadow mask), adds a slight bloom of the bright parts and darkens the corners.
## Its settings set the shader's uniforms, or the scope, at once when changed (option_changed). View
## only. No flags or env vars.

const SHADER := """
shader_type canvas_item;
uniform sampler2D screen : hint_screen_texture, filter_linear;
uniform float curvature = 0.4;
uniform float scanlines = 0.6;
uniform float bloom = 0.4;
// given by the game (ViewRegistry): the original's screen, its pixel in window pixels, its place
uniform vec2 original_size = vec2(320.0, 200.0);
uniform vec2 window_scale = vec2(1.0, 1.0);
uniform vec4 original_rect = vec4(0.0, 0.0, 320.0, 200.0);

vec2 bend(vec2 uv) {
	vec2 c = uv * 2.0 - 1.0;
	c *= 1.0 + curvature * 0.12 * dot(c.yx, c.yx);
	return c * 0.5 + 0.5;
}

void fragment() {
	vec2 uv = bend(SCREEN_UV);
	if (uv.x < 0.0 || uv.x > 1.0 || uv.y < 0.0 || uv.y > 1.0) {
		COLOR = vec4(0.0, 0.0, 0.0, 1.0);
	} else {
		vec2 px = SCREEN_PIXEL_SIZE;
		vec3 col = texture(screen, uv).rgb;
		// bloom: the bright parts of a small blur added back
		vec3 glow = vec3(0.0);
		for (int i = -2; i <= 2; i++) {
			for (int j = -2; j <= 2; j++) {
				vec3 s = texture(screen, uv + vec2(float(i), float(j)) * px * 3.0).rgb;
				glow += max(s - 0.55, 0.0);
			}
		}
		col += bloom * glow / 25.0 * 2.5;
		// scanlines: the original's rows (original_size.y of them), the gap between them darker
		float row = fract((uv.y / SCREEN_PIXEL_SIZE.y - original_rect.y) / window_scale.y);
		col *= 1.0 - scanlines * 0.45 * smoothstep(0.35, 0.5, abs(row - 0.5));
		// a faint aperture grille
		float m = mod(FRAGCOORD.x, 3.0);
		vec3 mask = vec3(m < 1.0 ? 1.0 : 0.85, (m >= 1.0 && m < 2.0) ? 1.0 : 0.85, m >= 2.0 ? 1.0 : 0.85);
		col *= mix(vec3(1.0), mask, scanlines * 0.5);
		// dark corners
		vec2 d = uv - 0.5;
		col *= 1.0 - (0.4 + curvature * 0.3) * dot(d, d) * 1.6;
		COLOR = vec4(col * (1.0 + scanlines * 0.15), 1.0);
	}
}
"""

const PASS := "crt_look.crt"

var _material: ShaderMaterial


func _plugin_loaded() -> void:
	var shader := Shader.new()
	shader.code = SHADER
	_material = ShaderMaterial.new()
	_material.shader = shader
	for key in ["curvature", "scanlines", "bloom"]:
		_material.set_shader_parameter(key, int(get_option(key)) / 10.0)
	game.views.add_pass(PASS, _material, 100, info.id, _scope(get_option("where")))


func _option_changed(plugin_id: String, key: String, value: Variant) -> void:
	if plugin_id != info.id:
		return
	if key in ["curvature", "scanlines", "bloom"]:
		_material.set_shader_parameter(key, int(value) / 10.0)
	elif key == "where":
		game.views.set_pass_scope(PASS, _scope(value))


## The "Where" setting as a pass scope.
static func _scope(where: Variant) -> String:
	match str(where):
		"Race":
			return ViewRegistry.SCOPE_RACE
		"Menus":
			return ViewRegistry.SCOPE_MENUS
	return ViewRegistry.SCOPE_BOTH
