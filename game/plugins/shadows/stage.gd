extends RefCounted
## The shading stage's GLSL (ViewRegistry.set_shading): the sun, the depth
## written as colour, the shadow maps' lookup and the shadow colours.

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
## The lakes' material, which no other face has.
const WATER := 100
## Water's refractive index, a physical fact.
const WATER_INDEX := 1.33
## Design choice: how deep the lakes' pretend bed lies, in world units (a tile
## is 10.24). A deeper bed shifts the shadows on the water more.
const WATER_DEPTH := 0.4
## A track triangle must be this much nearer the sun (world units) to shade a
## point: the build's and the shader's transforms round apart.
const TRACK_EPS := 1e-3
## The race's view and a seat view (TrackView.seat), each with its own maps,
## and the car menu's car (ViewRegistry.MENU_VIEW), with one car map.
const VIEWS := [0, 1, ViewRegistry.MENU_VIEW]
const CARS := 2

## Global uniform names. A map's `_from` takes world to its texture's UV, and
## its `_texel` is (texel size, 1 when drawn); `depth` is (lowest, span).
const TABLE := "shadows_table"
const PALETTE := "shadows_palette"
## The track's triangles, grid and signs (track_casters.gd), for both seats.
const TRIANGLES := "shadows_triangles"
const CELLS := "shadows_cells"
const REFS := "shadows_refs"
const SIGNS := "shadows_signs"
const GRID := "shadows_grid"
const GRID_SIZE := "shadows_grid_size"
## The track map (track_map.gd), its (left, top, 1 / texel, 0) and its size.
const TRACK_MAP := "shadows_track_map"
const TRACK_MAP_PLACE := "shadows_track_map_place"
const TRACK_MAP_SIZE := "shadows_track_map_size"
## The track map's number for a texel that a triangle's edge crosses, or that
## an animated element touches in any pose.
const EDGE := DIGITS * DIGITS * DIGITS - 1
## The paint the animated elements show now (frame animated_paint).
const POSE := "shadows_pose"
## The track's float textures hold their lists in rows of this many texels.
const ROW := 4096


static func to_sun() -> Vector3:
	var b := deg_to_rad(SUN_BEARING)
	var h := deg_to_rad(SUN_HEIGHT)
	return Vector3(cos(h) * sin(b), sin(h), -cos(h) * cos(b))


## `n` as three base-DIGITS digits from LOWEST_CODE, as depth_colour does.
static func id_code(n: int) -> Color:
	var high := n / (DIGITS * DIGITS)
	var middle := (n / DIGITS) % DIGITS
	var low := n % DIGITS
	return Color8(high + LOWEST_CODE, middle + LOWEST_CODE, low + LOWEST_CODE)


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


static func depth_name(seat: int) -> String:
	return "shadows_%d_depth" % seat


static func car_name(seat: int, i: int) -> String:
	return "shadows_%d_car_%d" % [seat, i]


static func moving_name(seat: int) -> String:
	return "shadows_%d_moving" % seat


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
		"lowest": LOWEST_CODE, "digits": DIGITS, "row": ROW,
		"offset": "%.3f" % OFFSET_TEXELS, "bias": "%.3f" % BIAS_TEXELS, "half_diagonal": "%.4f" % HALF_DIAGONAL, "eps": "%.6f" % TRACK_EPS,
		"triangles": TRIANGLES, "cells": CELLS, "refs": REFS, "signs": SIGNS,
		"grid": GRID, "grid_size": GRID_SIZE, "pose": POSE, "edge": EDGE,
		"water": WATER, "water_index": "%.3f" % WATER_INDEX, "water_depth": "%.3f" % WATER_DEPTH,
		"water_back": _vec(water_back()),
		"map": TRACK_MAP, "map_place": TRACK_MAP_PLACE, "map_size": TRACK_MAP_SIZE,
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
	out.append(WATER_CODE.format(names))
	out.append(SHADE_CODE if scenery else CAST_ONLY_CODE)
	return "\n".join(out)


## From a pretend bed point back up along the sun's ray in the water to the
## surface: the horizontal part of the sun's direction shrinks by the index.
static func water_back() -> Vector3:
	var sun := to_sun()
	var flat := Vector2(sun.x, sun.z) / WATER_INDEX
	var up := sqrt(1.0 - flat.length_squared())
	return Vector3(flat.x / up, 1.0, flat.y / up) * WATER_DEPTH


static func _vec(v: Vector3) -> String:
	return "vec3(%.9f, %.9f, %.9f)" % [v.x, v.y, v.z]


static func _track_code(names: Dictionary) -> String:
	var out := PackedStringArray()
	for sampler in [TRIANGLES, CELLS, REFS, SIGNS, TRACK_MAP]:
		out.append("global uniform sampler2D %s;" % sampler)
	out.append("global uniform vec4 %s;" % TRACK_MAP_PLACE)
	out.append("global uniform vec2 %s;" % TRACK_MAP_SIZE)
	out.append("global uniform vec4 %s;" % GRID)
	out.append("global uniform vec2 %s;" % GRID_SIZE)
	out.append("global uniform float %s;" % POSE)
	out.append(TRACK_CODE.format(names))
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

## The track's shadow lookup, in race views only. On a Mac, Godot's 2D renderer
## leaves a shader eight textures, too few for the car menu's with these.
const TRACK_CODE := """
const vec3 SUN_X = {sun_x};
const vec3 SUN_Y = {sun_y};
ivec2 texel_at(int i) {
	return ivec2(i % {row}, i / {row});
}
float cross2(vec2 u, vec2 v) {
	return u.x * v.y - u.y * v.x;
}
// a standing track triangle covers the point, seen from the sun, nearer it
bool exact_track_shadow(vec3 world) {
	vec2 q = vec2(dot(world, SUN_X), dot(world, SUN_Y));
	float depth = dot(world, TO_SUN);
	ivec2 g = ivec2(floor((q - {grid}.xy) * {grid}.z));
	ivec2 size = ivec2({grid_size});
	if (g.x < 0 || g.y < 0 || g.x >= size.x || g.y >= size.y)
		return false;
	vec2 cell = texelFetch({cells}, texel_at(g.y * size.x + g.x), 0).xy;
	int first = int(cell.x);
	int count = int(cell.y);
	for (int k = 0; k < count; k++) {
		// the entry's plane first: most triangles lie farther from the sun
		vec4 ref = texelFetch({refs}, texel_at(first + k), 0);
		vec3 plane = ref.yzw;
		if (!(plane.x * q.x + plane.y * q.y + plane.z > depth + {eps}))
			continue;
		int t = 3 * int(ref.x);
		vec4 ab = texelFetch({triangles}, texel_at(t), 0);
		vec4 c = texelFetch({triangles}, texel_at(t + 1), 0);
		if (texelFetch({signs}, ivec2(int(c.z), 0), 0).r < 0.5)
			continue;
		if (c.w > 0.5 && abs(c.w - 1.0 - {pose}) > 0.5)
			continue;
		float e0 = cross2(ab.zw - ab.xy, q - ab.xy);
		float e1 = cross2(c.xy - ab.zw, q - ab.zw);
		float e2 = cross2(ab.xy - c.xy, q - c.xy);
		bool inside = (e0 >= 0.0 && e1 >= 0.0 && e2 >= 0.0) || (e0 <= 0.0 && e1 <= 0.0 && e2 <= 0.0);
		if (inside)
			return true;
	}
	return false;
}
// the map's triangle at the point, unless its texel is EDGE (track_map.gd)
bool track_shadow(vec3 world) {
	vec2 q = vec2(dot(world, SUN_X), dot(world, SUN_Y));
	ivec2 at = ivec2(floor(vec2(q.x - {map_place}.x, {map_place}.y - q.y) * {map_place}.z));
	if (at.x < 0 || at.y < 0 || at.x >= int({map_size}.x) || at.y >= int({map_size}.y))
		return false;
	ivec3 d = ivec3(round(texelFetch({map}, at, 0).rgb * 255.0)) - {lowest};
	if (d.r < 0)
		return false;
	int n = (d.r * DIGITS + d.g) * DIGITS + d.b;
	if (n == {edge})
		return exact_track_shadow(world);
	vec3 plane = texelFetch({triangles}, texel_at(3 * (n - 1) + 2), 0).xyz;
	return plane.x * q.x + plane.y * q.y + plane.z > dot(world, TO_SUN) + {eps};
}
"""

## The place to look up a pixel's shadow. On a lake the shadow lies on the bed,
## so it is where the sunlight that reaches the bed entered the water.
const WATER_CODE := """
vec3 shadow_point(vec3 world, vec3 eye, int material) {
	if (material != {water})
		return world;
	vec3 down = refract(normalize(eye), vec3(0.0, 1.0, 0.0), 1.0 / {water_index});
	return world + down * ({water_depth} / -down.y) + {water_back};
}
"""

const SHADE_CODE := """
vec3 stage_shade(vec3 colour, vec3 world, vec3 facing, int material, vec3 eye) {
	float light = dot(facing, facing) > 0.0 ? dot(facing, TO_SUN) / FULL_LIGHT : 1.0;
	if (light > 0.0 && in_shadow(shadow_point(world, eye, material), facing))
		light = 0.0;
	return lit_colour(colour, light);
}
"""

## Only the maps' shadows, on faces towards the sun; every other colour stays.
const CAST_ONLY_CODE := """
vec3 stage_shade(vec3 colour, vec3 world, vec3 facing, int material, vec3 eye) {
	bool sunlit = dot(facing, facing) == 0.0 || dot(facing, TO_SUN) > 0.0;
	return sunlit && in_shadow(shadow_point(world, eye, material), facing) ? lit_colour(colour, 0.0) : colour;
}
"""
