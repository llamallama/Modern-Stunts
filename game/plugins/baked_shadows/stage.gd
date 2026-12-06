extends RefCounted
## The shading stage's GLSL (ViewRegistry.set_shading): sun, depth colours,
## moving things' maps, track casters near the cars, and shadow colours.

## Design choice: the sun's bearing from north (-z) towards east (+x), and
## its height, in degrees.
const SUN_BEARING := 225.0
const SUN_HEIGHT := 42.0
## A shadowed colour is the palette colour nearest to the colour times this.
const SHADE := 0.6
## Design choice: a face at least this lit (the cosine to the sun) keeps its
## colour; below, it darkens towards the shadow colour as it turns away.
const FULL_LIGHT := 0.5
## Design choice: palette shades from the shadow colour to the full colour.
const LEVELS := 8
## Godot's colour round trip keeps 8-bit codes 56 to 255 exact and changes
## 1 to 55, so a depth is three base-200 digits stored from code 56.
const LOWEST_CODE := 56
const DIGITS := 200
## Design choice against a face shadowing itself: a lit point is looked up
## this many texels out along its normal, past its own texel's depth step.
const OFFSET_TEXELS := 1.5
## Design choice: a caster must be this many texels nearer the sun, plus
## the depth a tilted face spans between a texel's centre and its corner.
const BIAS_TEXELS := 1.0
const HALF_DIAGONAL := 0.7071
## Half floats keep car-local depths under 8 to 1/128 (near_casters.gd). A
## track triangle must be this much nearer the sun to shade a car's point.
const NEAR_EPS := 0.02
## The race's view and a seat view (TrackView.seat), each with its own maps,
## and the car menu's car (ViewRegistry.MENU_VIEW), with one car map.
const VIEWS := [0, 1, ViewRegistry.MENU_VIEW]
const CARS := 2

## Global uniform names. A map's `_from` takes world to its texture's UV, and
## its `_texel` is (texel size, 1 when drawn); `depth` is (lowest, span).
const TABLE := "baked_shadows_table"
const PALETTE := "baked_shadows_palette"
## Per car: its track casters (near_casters.gd), their box across the rays
## (centre x, centre y, half side, count) and depth span (centre, half).
const NEAR := "baked_shadows_near_%d"


static func to_sun() -> Vector3:
	var b := deg_to_rad(SUN_BEARING)
	var h := deg_to_rad(SUN_HEIGHT)
	return Vector3(cos(h) * sin(b), sin(h), -cos(h) * cos(b))


## x and y across the sun's rays, z towards the sun.
static func sun_axes() -> Basis:
	var z := to_sun()
	var x := (Vector3.RIGHT - z * z.x).normalized()
	return Basis(x, z.cross(x), z)


## `rgb` (sRGB, 0 to 1) in CIELAB (D65). menu_shadow.gd's shader repeats it
## for one colour, so change both together.
static func lab(rgb: Vector3) -> Vector3:
	var linear := Vector3.ZERO
	for i in 3:
		var c := rgb[i]
		linear[i] = c / 12.92 if c <= 0.04045 else pow((c + 0.055) / 1.055, 2.4)
	var xyz := Vector3(
		linear.dot(Vector3(0.4124, 0.3576, 0.1805)) / 0.95047,
		linear.dot(Vector3(0.2126, 0.7152, 0.0722)),
		linear.dot(Vector3(0.0193, 0.1192, 0.9505)) / 1.08883)
	var f := Vector3.ZERO
	for i in 3:
		f[i] = pow(xyz[i], 1.0 / 3.0) if xyz[i] > 0.008856 else 7.787 * xyz[i] + 16.0 / 116.0
	return Vector3(116.0 * f.y - 16.0, 500.0 * (f.x - f.y), 200.0 * (f.y - f.z))


static func near_name(car: int) -> String:
	return NEAR % car


static func depth_name(seat: int) -> String:
	return "baked_shadows_%d_depth" % seat


static func car_name(seat: int, i: int) -> String:
	return "baked_shadows_%d_car_%d" % [seat, i]


static func moving_name(seat: int) -> String:
	return "baked_shadows_%d_moving" % seat


## A view's maps: in a race the cars' and the moving drawings', in the car
## menu its car's.
static func map_names(seat: int) -> PackedStringArray:
	if seat == ViewRegistry.MENU_VIEW:
		return PackedStringArray([car_name(seat, 0)])
	var names := PackedStringArray()
	for i in CARS:
		names.append(car_name(seat, i))
	names.append(moving_name(seat))
	return names


## The stage's GLSL; without `scenery` the track casts nothing and no face
## darkens as it turns from the sun.
static func code(scenery: bool) -> String:
	var sun := sun_axes()
	var names := {
		"sun": _vec(sun.z), "sun_x": _vec(sun.x), "sun_y": _vec(sun.y), "table": TABLE,
		"palette": PALETTE, "levels": LEVELS, "full_light": "%.3f" % FULL_LIGHT,
		"lowest": LOWEST_CODE, "digits": DIGITS,
		"offset": "%.3f" % OFFSET_TEXELS, "bias": "%.3f" % BIAS_TEXELS, "half_diagonal": "%.4f" % HALF_DIAGONAL,
		"eps": "%.4f" % NEAR_EPS,
	}
	var out := PackedStringArray()
	for sampler in [TABLE, PALETTE]:
		out.append("global uniform sampler2D %s;" % sampler)
	out.append(COMMON.format(names))
	var track := _track_code(names)
	for seat: int in VIEWS:
		out.append("#if STAGE_SEAT == %d" % seat)
		if scenery and seat != ViewRegistry.MENU_VIEW:
			out.append(track)
		out.append(_seat_code(seat, scenery))
		out.append("#endif")
	out.append(SHADE_CODE if scenery else CAST_ONLY_CODE)
	return "\n".join(out)


static func _vec(v: Vector3) -> String:
	return "vec3(%.9f, %.9f, %.9f)" % [v.x, v.y, v.z]


static func _track_code(names: Dictionary) -> String:
	var out := PackedStringArray()
	var tests := PackedStringArray()
	for car in CARS:
		out.append("global uniform sampler2D %s;" % near_name(car))
		out.append("global uniform vec4 %s_box;" % near_name(car))
		out.append("global uniform vec2 %s_depth;" % near_name(car))
		tests.append("\tif (near_shadow(%s, %s_box, %s_depth, world)) return true;" % [near_name(car), near_name(car), near_name(car)])
	out.append(TRACK_CODE.format(names))
	out.append("bool track_shadow(vec3 world) {\n%s\n\treturn false;\n}" % "\n".join(tests))
	return "\n".join(out)


## The view's maps and the functions that read them; the car menu has no
## track.
static func _seat_code(seat: int, scenery: bool) -> String:
	var out := PackedStringArray(["global uniform vec2 %s;" % depth_name(seat)])
	var tests := PackedStringArray()
	for map in map_names(seat):
		out.append("global uniform sampler2D %s;" % map)
		out.append("global uniform mat4 %s_from;" % map)
		out.append("global uniform vec2 %s_texel;" % map)
		tests.append("\tif (map_test(%s, %s_from, %s_texel, %s, world, facing) == 1) return true;" % [map, map, map, depth_name(seat)])
	out.append("vec3 stage_depth(vec3 world) {\n\treturn depth_colour(world, %s);\n}" % depth_name(seat))
	var last := "track_shadow(world)" if scenery and seat != ViewRegistry.MENU_VIEW else "false"
	out.append("bool in_shadow(vec3 world, vec3 facing) {\n%s\n\treturn %s;\n}" % ["\n".join(tests), last])
	return "\n".join(out)


const COMMON := """
const vec3 TO_SUN = {sun};
const float FULL_LIGHT = {full_light};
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
	// a point with no face of its own looks up from towards the sun
	vec3 p = world + (dot(facing, facing) > 0.0 ? facing : TO_SUN) * texel.x * {offset};
	vec2 uv = (from * vec4(p, 1.0)).xy;
	if (uv.x < 0.0 || uv.y < 0.0 || uv.x >= 1.0 || uv.y >= 1.0)
		return -1;
	vec4 c = texelFetch(map, ivec2(uv * vec2(textureSize(map, 0))), 0);
	ivec3 d = ivec3(round(c.rgb * 255.0)) - {lowest};
	if (d.r < 0)
		return 0;
	float caster = range.x + float((d.r * DIGITS + d.g) * DIGITS + d.b) / TOP * range.y;
	// a lit face tilted by a from the sun climbs tan(a) per texel along it
	float lit = dot(facing, TO_SUN);
	float tilt = lit > 0.0 ? sqrt(max(1.0 - lit * lit, 0.0)) / lit : 0.0;
	return caster > dot(p, TO_SUN) + texel.x * ({bias} + {half_diagonal} * tilt) ? 1 : 0;
}
// light 0 is the shadow colour, 1 the colour itself; between, palette steps
vec3 lit_colour(vec3 colour, float light) {
	int level = int(round(clamp(light, 0.0, 1.0) * float({levels} - 1)));
	if (level == {levels} - 1)
		return colour;
	ivec3 k = ivec3(round(colour * 63.0));
	ivec2 cell = ivec2(k.r + 64 * (k.b % 8), k.g + 64 * (k.b / 8) + 512 * level);
	int index = int(round(texelFetch({table}, cell, 0).r * 255.0));
	return texelFetch({palette}, ivec2(index, 0), 0).rgb;
}
"""

## The track's shadow on a car, in race views only: a car's casters, in
## numbers from its box's centre, each triangle as three texels.
const TRACK_CODE := """
const vec3 SUN_X = {sun_x};
const vec3 SUN_Y = {sun_y};
float cross2(vec2 u, vec2 v) {
	return u.x * v.y - u.y * v.x;
}
bool near_shadow(sampler2D casters, vec4 box, vec2 span, vec3 world) {
	vec2 q = vec2(dot(world, SUN_X), dot(world, SUN_Y)) - box.xy;
	float depth = dot(world, TO_SUN) - span.x;
	if (abs(q.x) > box.z || abs(q.y) > box.z || abs(depth) > span.y)
		return false;
	for (int k = 0; k < int(box.w); k++) {
		vec4 ab = texelFetch(casters, ivec2(3 * k, 0), 0);
		vec4 c_depths = texelFetch(casters, ivec2(3 * k + 1, 0), 0);
		float c_depth = texelFetch(casters, ivec2(3 * k + 2, 0), 0).r;
		vec2 a = ab.xy;
		vec2 b = ab.zw;
		vec2 c = c_depths.xy;
		float area = cross2(b - a, c - a);
		float wa = cross2(b - q, c - q) / area;
		float wb = cross2(c - q, a - q) / area;
		float wc = 1.0 - wa - wb;
		if (wa < 0.0 || wb < 0.0 || wc < 0.0)
			continue;
		if (wa * c_depths.z + wb * c_depths.w + wc * c_depth > depth + {eps})
			return true;
	}
	return false;
}
"""

const SHADE_CODE := """
vec3 stage_shade(vec3 colour, vec3 world, vec3 facing) {
	float light = dot(facing, facing) > 0.0 ? dot(facing, TO_SUN) / FULL_LIGHT : 1.0;
	if (light > 0.0 && in_shadow(world, facing))
		light = 0.0;
	return lit_colour(colour, light);
}
"""

## Only the maps' shadows, on faces towards the sun; every other colour stays.
const CAST_ONLY_CODE := """
vec3 stage_shade(vec3 colour, vec3 world, vec3 facing) {
	bool sunlit = dot(facing, facing) == 0.0 || dot(facing, TO_SUN) > 0.0;
	return sunlit && in_shadow(world, facing) ? lit_colour(colour, 0.0) : colour;
}
"""
