extends RefCounted
## The shading stage's GLSL (ViewRegistry.set_shading): the sun, the depth
## written as colour, the shadow maps' lookup and the shadow colours.

## Design choice: the sun's bearing from north (-z) towards east (+x), and
## its height, in degrees.
const SUN_BEARING := 225.0
const SUN_HEIGHT := 42.0
## A shadowed colour is the palette colour nearest to the colour times this.
const SHADE := 0.6
## Depth is dot(world, TO_SUN) over this span, which holds the whole track.
const DEPTH_LOW := -400.0
const DEPTH_SPAN := 500.0
## Godot's colour round trip keeps 8-bit codes 56 to 255 exact and changes
## 1 to 55, so a depth is three base-200 digits stored from code 56.
const LOWEST_CODE := 56
const DIGITS := 200
## A lit face's point moves out this many texels along its normal before the
## lookup, and a caster must be this many texels nearer the sun.
const OFFSET_TEXELS := 1.5
const BIAS_TEXELS := 1.0

## Global uniform names; a map's `_from` takes world to its texture's UV, and
## its `_texel` is (texel size, 1 when drawn).
const TABLE := "shadows_table"
const CASCADE := "shadows_cascade_%d"
const CAR := "shadows_car_%d"
const CARS := 2


static func to_sun() -> Vector3:
	var b := deg_to_rad(SUN_BEARING)
	var h := deg_to_rad(SUN_HEIGHT)
	return Vector3(cos(h) * sin(b), sin(h), -cos(h) * cos(b))


## Every map's global uniform base name: the cascades, then the cars'.
static func map_names(cascades: int) -> PackedStringArray:
	var names := PackedStringArray()
	for i in cascades:
		names.append(CASCADE % i)
	for i in CARS:
		names.append(CAR % i)
	return names


static func code(cascades: int) -> String:
	var sun := to_sun()
	var out := PackedStringArray()
	out.append("global uniform sampler2D %s;" % TABLE)
	for map in map_names(cascades):
		out.append("global uniform sampler2D %s;" % map)
		out.append("global uniform mat4 %s_from;" % map)
		out.append("global uniform vec2 %s_texel;" % map)
	out.append(COMMON.format({
		"sun": "vec3(%.9f, %.9f, %.9f)" % [sun.x, sun.y, sun.z],
		"low": "%.1f" % DEPTH_LOW, "span": "%.1f" % DEPTH_SPAN,
		"lowest": LOWEST_CODE, "digits": DIGITS, "shade": "%.3f" % SHADE,
		"offset": "%.3f" % OFFSET_TEXELS, "bias": "%.3f" % BIAS_TEXELS,
		"table": TABLE,
	}))
	# cars first: their maps are finer than any cascade
	var tests := PackedStringArray()
	for i in CARS:
		var car := CAR % i
		tests.append("\tif (map_test(%s, %s_from, %s_texel, world, facing) == 1) return true;" % [car, car, car])
	for i in cascades:
		var map := CASCADE % i
		tests.append("\tint c%d = map_test(%s, %s_from, %s_texel, world, facing);" % [i, map, map, map])
		tests.append("\tif (c%d >= 0) return c%d == 1;" % [i, i])
	out.append("bool in_shadow(vec3 world, vec3 facing) {\n%s\n\treturn false;\n}" % "\n".join(tests))
	out.append(SHADE_CODE)
	return "\n".join(out)


const COMMON := """
const vec3 TO_SUN = {sun};
const int DIGITS = {digits};
float sun_depth(vec3 world) {
	return dot(world, TO_SUN);
}
vec3 stage_depth(vec3 world) {
	float top = float(DIGITS * DIGITS * DIGITS - 1);
	int n = int(clamp((sun_depth(world) - {low}) / {span}, 0.0, 1.0) * top);
	ivec3 d = ivec3(n / (DIGITS * DIGITS), (n / DIGITS) % DIGITS, n % DIGITS);
	return (vec3(d) + float({lowest})) / 255.0;
}
// -1 outside the map or not drawn, 0 lit, 1 shadowed
int map_test(sampler2D map, mat4 from, vec2 texel, vec3 world, vec3 facing) {
	if (texel.y < 0.5)
		return -1;
	vec3 p = world + facing * texel.x * {offset};
	vec2 uv = (from * vec4(p, 1.0)).xy;
	if (uv.x < 0.0 || uv.y < 0.0 || uv.x >= 1.0 || uv.y >= 1.0)
		return -1;
	vec4 c = texelFetch(map, ivec2(uv * vec2(textureSize(map, 0))), 0);
	ivec3 d = ivec3(round(c.rgb * 255.0)) - {lowest};
	if (d.r < 0)
		return 0;
	float n = float((d.r * DIGITS + d.g) * DIGITS + d.b);
	float caster = {low} + n / float(DIGITS * DIGITS * DIGITS - 1) * {span};
	return caster > sun_depth(p) + texel.x * {bias} ? 1 : 0;
}
vec3 shadow_colour(vec3 colour) {
	ivec3 k = ivec3(round(colour * 63.0));
	vec4 s = texelFetch({table}, ivec2(k.r + 64 * (k.b % 8), k.g + 64 * (k.b / 8)), 0);
	return s.a > 0.5 ? s.rgb : colour * {shade};
}
"""

const SHADE_CODE := """
vec3 stage_shade(vec3 colour, vec3 world, vec3 facing, int seat) {
	if (seat != 0)
		return colour;
	bool away = dot(facing, facing) > 0.0 && dot(facing, TO_SUN) <= 0.0;
	return away || in_shadow(world, facing) ? shadow_colour(colour) : colour;
}
"""
