extends RefCounted
## The shading stage's GLSL (ViewRegistry.set_shading): the sun, the depth
## written as colour, the shadow maps' lookup and the shadow colours.

## Design choice: the sun's bearing from north (-z) towards east (+x), and
## its height, in degrees.
const SUN_BEARING := 225.0
const SUN_HEIGHT := 42.0
## A shadowed colour is the palette colour nearest to the colour times this.
const SHADE := 0.6
## Godot's colour round trip keeps 8-bit codes 56 to 255 exact and changes
## 1 to 55, so a depth is three base-200 digits stored from code 56.
const LOWEST_CODE := 56
const DIGITS := 200
## Design choice against a face shadowing itself: a lit point is looked up
## this many texels out along its normal, past its own texel's depth step.
const OFFSET_TEXELS := 1.5
## Design choice: a caster must be this many texels nearer the sun.
const BIAS_TEXELS := 1.0
## The race's view and a seat view (TrackView.seat), each with its own maps.
const SEATS := 2
const CARS := 2

## Global uniform names. A map's `_from` takes world to its texture's UV, and
## its `_texel` is (texel size, 1 when drawn); `depth` is (lowest, span).
const TABLE := "shadows_table"


static func to_sun() -> Vector3:
	var b := deg_to_rad(SUN_BEARING)
	var h := deg_to_rad(SUN_HEIGHT)
	return Vector3(cos(h) * sin(b), sin(h), -cos(h) * cos(b))


static func depth_name(seat: int) -> String:
	return "shadows_%d_depth" % seat


static func cascade_name(seat: int, i: int) -> String:
	return "shadows_%d_cascade_%d" % [seat, i]


static func car_name(seat: int, i: int) -> String:
	return "shadows_%d_car_%d" % [seat, i]


static func moving_name(seat: int) -> String:
	return "shadows_%d_moving" % seat


## A seat's maps, finest first: the cars', the moving drawings', the cascades.
static func map_names(seat: int, cascades: int) -> PackedStringArray:
	var names := PackedStringArray()
	for i in CARS:
		names.append(car_name(seat, i))
	names.append(moving_name(seat))
	for i in cascades:
		names.append(cascade_name(seat, i))
	return names


static func code(cascades: int) -> String:
	var sun := to_sun()
	var out := PackedStringArray(["global uniform sampler2D %s;" % TABLE])
	out.append(COMMON.format({
		"sun": "vec3(%.9f, %.9f, %.9f)" % [sun.x, sun.y, sun.z], "table": TABLE,
		"lowest": LOWEST_CODE, "digits": DIGITS,
		"offset": "%.3f" % OFFSET_TEXELS, "bias": "%.3f" % BIAS_TEXELS,
	}))
	for seat in SEATS:
		out.append("#if STAGE_SEAT == %d" % seat)
		out.append(_seat_code(seat, cascades))
		out.append("#endif")
	out.append(SHADE_CODE)
	return "\n".join(out)


## The seat's maps and the functions that read them.
static func _seat_code(seat: int, cascades: int) -> String:
	var out := PackedStringArray(["global uniform vec2 %s;" % depth_name(seat)])
	var tests := PackedStringArray()
	var maps := map_names(seat, cascades)
	for i in maps.size():
		var map := maps[i]
		out.append("global uniform sampler2D %s;" % map)
		out.append("global uniform mat4 %s_from;" % map)
		out.append("global uniform vec2 %s_texel;" % map)
		var test := "map_test(%s, %s_from, %s_texel, %s, world, facing)" % [map, map, map, depth_name(seat)]
		if i < CARS + 1:
			# a moving drawing's map holds only it: the track can still shadow
			tests.append("\tif (%s == 1) return true;" % test)
		else:
			# the first cascade that holds the point decides
			tests.append("\tint c%d = %s;\n\tif (c%d >= 0) return c%d == 1;" % [i, test, i, i])
	out.append("vec3 stage_depth(vec3 world) {\n\treturn depth_colour(world, %s);\n}" % depth_name(seat))
	out.append("bool in_shadow(vec3 world, vec3 facing) {\n%s\n\treturn false;\n}" % "\n".join(tests))
	return "\n".join(out)


const COMMON := """
const vec3 TO_SUN = {sun};
const int DIGITS = {digits};
const float TOP = float(DIGITS * DIGITS * DIGITS - 1);
vec3 depth_colour(vec3 world, vec2 range) {
	int n = int(clamp((dot(world, TO_SUN) - range.x) / range.y, 0.0, 1.0) * TOP);
	ivec3 d = ivec3(n / (DIGITS * DIGITS), (n / DIGITS) % DIGITS, n % DIGITS);
	return (vec3(d) + float({lowest})) / 255.0;
}
// -1 outside the map or not drawn, 0 lit, 1 shadowed
int map_test(sampler2D map, mat4 from, vec2 texel, vec2 range, vec3 world, vec3 facing) {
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
	float caster = range.x + float((d.r * DIGITS + d.g) * DIGITS + d.b) / TOP * range.y;
	return caster > dot(p, TO_SUN) + texel.x * {bias} ? 1 : 0;
}
vec3 shadow_colour(vec3 colour) {
	ivec3 k = ivec3(round(colour * 63.0));
	return texelFetch({table}, ivec2(k.r + 64 * (k.b % 8), k.g + 64 * (k.b / 8)), 0).rgb;
}
"""

const SHADE_CODE := """
vec3 stage_shade(vec3 colour, vec3 world, vec3 facing) {
	bool away = dot(facing, facing) > 0.0 && dot(facing, TO_SUN) <= 0.0;
	return away || in_shadow(world, facing) ? shadow_colour(colour) : colour;
}
"""
