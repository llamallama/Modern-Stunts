extends RefCounted
## The track surface step's GLSL (ViewRegistry.set_track_surface): grain on
## asphalt, from value noise on the 3D world point, so a loop or a bank needs
## no mapping and no seam shows.

## The views that draw a track: the race's and a seat view's.
const SEATS := [0, 1]
## Design choice: the pixel angle (radians) before a view's first picture,
## about a 1440-pixel-high view at a 40 degree field of view.
const START_PIXEL := 0.0008

## Which of the three looks is on: 1 fine, 2 chippings, 3 worn.
const LOOK := 1

## The original's asphalt grey, which also colours the ground of a track that
## draws its ground as shapes. The other greys are the original's greys on
## terrain and are asphalt only there; the dithered ones only on elements.
const ASPHALT := 19
const ASPHALT_ELEMENT := [22, 23]
const ASPHALT_TERRAIN := [20, 56, 57, 58]

## Design choice: world units of one noise cell in each grain layer, from a
## speckle that shows only near the car to a wide mottling.
const SPECKLE_CELL := 0.012
const GRAIN_CELL := 0.03
const MOTTLE_CELL := 0.09
## Design choice: how far each grain layer moves the brightness (a fraction).
const SPECKLE_AMOUNT := 0.07
const GRAIN_AMOUNT := 0.05
const MOTTLE_AMOUNT := 0.04
## Design choice (look 2): stones fill this share of the cells, are this much
## lighter, and span this share of their cell across.
const STONE_CELL := 0.07
const STONE_SHARE := 0.14
const STONE_LIFT := 0.3
const STONE_SIZE := 0.3
## Design choice (look 2): the stones lighten the road on average, so the
## rest of it gets darker by about this much to keep the plain colour.
const STONE_SHIFT := 0.02
## Design choice (look 3): the sizes of the soft patches, mixed so wide
## ground shows no even blobs, and how far each moves the brightness.
const PATCH_CELLS := [0.7, 1.9, 5.3]
const PATCH_AMOUNTS := [0.05, 0.045, 0.04]
## A layer is whole once its cell is this many pixels wide on the road, and
## gone at half of that: below two pixels a grain cannot be sampled.
const WHOLE_PIXELS := 4.0
const GONE_PIXELS := 2.0
## Design choice: each layer samples a copy of the world turned by its own
## fixed angle (radians) about its own axis, so cells line up with no row of
## the track.
const TURNS := [[Vector3(1.0, 2.0, 3.0), 0.61], [Vector3(2.0, -1.0, 2.0), 1.07], [Vector3(-3.0, 1.0, 1.0), 0.83]]

const GLSL := """
@PIXEL_GLOBALS
uint road_texture_mix(uint h) {
	h ^= h >> 16u;
	h *= 0x7feb352du;
	h ^= h >> 15u;
	h *= 0x846ca68bu;
	h ^= h >> 16u;
	return h;
}

// The whole integer cell goes into the hash: the pattern never repeats.
float road_texture_hash(ivec3 c) {
	uint h = road_texture_mix(uint(c.x));
	h = road_texture_mix(h + uint(c.y));
	h = road_texture_mix(h + uint(c.z));
	return float(h >> 8u) / 16777216.0;
}

float road_texture_cell(vec3 p, float cell) {
	return road_texture_hash(ivec3(floor(p / cell)));
}

float road_texture_noise(vec3 p, float cell) {
	vec3 q = p / cell;
	ivec3 i = ivec3(floor(q));
	vec3 f = q - vec3(i);
	f = f * f * (3.0 - 2.0 * f);
	float x00 = mix(road_texture_hash(i), road_texture_hash(i + ivec3(1, 0, 0)), f.x);
	float x10 = mix(road_texture_hash(i + ivec3(0, 1, 0)), road_texture_hash(i + ivec3(1, 1, 0)), f.x);
	float x01 = mix(road_texture_hash(i + ivec3(0, 0, 1)), road_texture_hash(i + ivec3(1, 0, 1)), f.x);
	float x11 = mix(road_texture_hash(i + ivec3(0, 1, 1)), road_texture_hash(i + ivec3(1, 1, 1)), f.x);
	return mix(mix(x00, x10, f.y), mix(x01, x11, f.y), f.z);
}

// A stone sits in a share of the cells, round and lighter, and none in the rest.
float road_texture_stone(vec3 p, float cell) {
	vec3 q = p / cell;
	ivec3 i = ivec3(floor(q));
	float h = road_texture_hash(i);
	if (h > @STONE_SHARE) return 0.0;
	vec3 centre = vec3(0.35) + 0.3 * vec3(road_texture_hash(i + ivec3(7, 0, 0)), road_texture_hash(i + ivec3(0, 7, 0)), road_texture_hash(i + ivec3(0, 0, 7)));
	float size = @STONE_SIZE * (0.5 + 0.5 * h / @STONE_SHARE);
	return 1.0 - smoothstep(0.6 * size, size, length(q - vec3(i) - centre));
}

// 1 while the layer's cell is wide on the road, 0 below two pixels.
float road_texture_fade(float cell, float pixel) {
	return smoothstep(@GONE_PIXELS * pixel, @WHOLE_PIXELS * pixel, cell);
}

bool road_texture_is_asphalt(int material, int part) {
	if (part == PART_FENCE) return false;
	if (material == @ASPHALT) return true;
	if (part == PART_ELEMENT) return @ELEMENT_TEST;
	if (part == PART_TERRAIN) return @TERRAIN_TEST;
	return false;
}

vec3 surface_shade(vec3 colour, int material, int part, vec3 world, vec3 facing, vec3 eye) {
	if (!road_texture_is_asphalt(material, part)) return colour;
	float pixel = ROAD_TEXTURE_PIXEL * dot(eye, eye) / max(abs(dot(facing, eye)), 1e-4);
	vec3 a = @TURN_0 * world;
	vec3 b = @TURN_1 * world;
	vec3 c = @TURN_2 * world;
	float grain = 0.0;
	grain += @SPECKLE_AMOUNT * (road_texture_cell(a, @SPECKLE_CELL) - 0.5) * 2.0 * road_texture_fade(@SPECKLE_CELL, pixel);
	grain += @GRAIN_AMOUNT * (road_texture_noise(b, @GRAIN_CELL) - 0.5) * 2.0 * road_texture_fade(@GRAIN_CELL, pixel);
	grain += @MOTTLE_AMOUNT * (road_texture_noise(c, @MOTTLE_CELL) - 0.5) * 2.0 * road_texture_fade(@MOTTLE_CELL, pixel);
@LOOK_CODE	return colour * (1.0 + grain);
}
"""

const STONES := """	grain += road_texture_fade(@STONE_CELL, pixel) * (@STONE_LIFT * road_texture_stone(b, @STONE_CELL) - @STONE_SHIFT);
"""
const PATCHES := """	grain += @PATCH_AMOUNT_0 * (road_texture_noise(a, @PATCH_CELL_0) - 0.5) * 2.0 * road_texture_fade(@PATCH_CELL_0, pixel);
	grain += @PATCH_AMOUNT_1 * (road_texture_noise(b, @PATCH_CELL_1) - 0.5) * 2.0 * road_texture_fade(@PATCH_CELL_1, pixel);
	grain += @PATCH_AMOUNT_2 * (road_texture_noise(c, @PATCH_CELL_2) - 0.5) * 2.0 * road_texture_fade(@PATCH_CELL_2, pixel);
"""


## The step's code for the look LOOK.
static func code() -> String:
	var out := GLSL.replace("@PIXEL_GLOBALS", _pixel_globals())
	out = out.replace("@LOOK_CODE", [STONES, PATCHES][LOOK - 2] if LOOK > 1 else "")
	var numbers := {
		"SPECKLE_CELL": SPECKLE_CELL, "GRAIN_CELL": GRAIN_CELL, "MOTTLE_CELL": MOTTLE_CELL,
		"SPECKLE_AMOUNT": SPECKLE_AMOUNT, "GRAIN_AMOUNT": GRAIN_AMOUNT, "MOTTLE_AMOUNT": MOTTLE_AMOUNT,
		"STONE_CELL": STONE_CELL, "STONE_SHARE": STONE_SHARE, "STONE_LIFT": STONE_LIFT,
		"STONE_SIZE": STONE_SIZE, "STONE_SHIFT": STONE_SHIFT,
		"WHOLE_PIXELS": WHOLE_PIXELS, "GONE_PIXELS": GONE_PIXELS, "ASPHALT": ASPHALT,
	}
	for i in PATCH_CELLS.size():
		numbers["PATCH_CELL_%d" % i] = PATCH_CELLS[i]
		numbers["PATCH_AMOUNT_%d" % i] = PATCH_AMOUNTS[i]
	for name: String in numbers:
		out = out.replace("@" + name, _real(numbers[name]))
	out = out.replace("@ELEMENT_TEST", _tests(ASPHALT_ELEMENT)).replace("@TERRAIN_TEST", _tests(ASPHALT_TERRAIN))
	for i in TURNS.size():
		out = out.replace("@TURN_%d" % i, _turn(TURNS[i][0], TURNS[i][1]))
	return out


## The pixel angle's global of each view, and the name the code reads it by.
static func _pixel_globals() -> String:
	var lines := PackedStringArray()
	for i in SEATS.size():
		lines.append("#%s STAGE_SEAT == %d" % ["if" if i == 0 else "elif", SEATS[i]])
		lines.append("global uniform float %s;" % pixel_name(SEATS[i]))
		lines.append("#define ROAD_TEXTURE_PIXEL %s" % pixel_name(SEATS[i]))
	lines.append("#else")
	lines.append("#define ROAD_TEXTURE_PIXEL %s" % _real(START_PIXEL))
	lines.append("#endif")
	return "\n".join(lines)


## The name of the global that holds the pixel angle of the view of `seat`.
static func pixel_name(seat: int) -> String:
	return "road_texture_pixel_%d" % seat


## A GLSL literal: an int stays an int.
static func _real(value: Variant) -> String:
	return str(value) if value is int else "%.5f" % value


## "material == a || material == b".
static func _tests(materials: Array) -> String:
	var tests := PackedStringArray()
	for material: int in materials:
		tests.append("material == %d" % material)
	return " || ".join(tests)


## A mat3 turning by `angle` about `axis`; GLSL fills it by columns.
static func _turn(axis: Vector3, angle: float) -> String:
	var b := Basis(axis.normalized(), angle)
	var cols := PackedStringArray()
	for column in [b.x, b.y, b.z]:
		cols.append("vec3(%s, %s, %s)" % [_real(column.x), _real(column.y), _real(column.z)])
	return "mat3(%s)" % ", ".join(cols)
