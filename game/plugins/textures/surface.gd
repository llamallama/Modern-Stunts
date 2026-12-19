extends RefCounted
## The track surface step's GLSL (ViewRegistry.set_track_surface): grain on
## asphalt from one small noise texture, which keeps it cheap on a handheld.

## Which of the three looks is on: 1 fine, 2 chippings, 3 worn.
const LOOK := 1

## The original's asphalt grey, on every part but the fence; its dithered
## greys on elements; its other greys on terrain.
const ASPHALT := 19
const ASPHALT_ELEMENT := [22, 23]
const ASPHALT_TERRAIN := [20, 56, 57, 58]

## The noise: a random grey per texel, mixed with wider ones so that some
## grain is left at any distance. Design choice: its size, seed and mix.
const NOISE_SIZE := 512
const NOISE_SEED := 7
const NOISE_OCTAVES := 4
const NOISE_GAIN := 0.7
## Design choice: world units of a grain, and how much it moves brightness.
const GRAIN_CELL := 0.004
const GRAIN_AMOUNT := 0.7
## Design choice: the soft patches, whose noise repeats only after the whole
## track, and their turn (radians), so no patch lines up with the road.
const PATCH_CELL := 0.61
const PATCH_AMOUNT := 0.3
const PATCH_TURN := 0.6
## Design choice (look 2): light stones where the noise passes STONE_LOW.
const STONE_CELL := 0.006
const STONE_LOW := 0.64
const STONE_HIGH := 0.74
const STONE_LIFT := 0.6
## Design choice (look 3): stronger patches, and smaller ones among them.
const WORN_AMOUNT := 0.75
const WORN_CELL := 0.17
const WORN_SMALL_AMOUNT := 0.4
## A face steeper than this (its normal's height) takes the noise from the
## side. No road face of the original's lies within 0.09 of it.
const STEEP := 0.6

const NOISE := "textures_noise"
## The race's view and a seat view (STAGE_SEAT), each with its pixel angle.
const SEATS := [0, 1]
## The pixel angle before a view's first picture: 900 lines at fov 65.
const START_PIXEL := 0.0014

const GLSL := """
global uniform sampler2D {noise} : repeat_enable, filter_linear_mipmap_anisotropic;
{pixel_globals}
const mat2 TEXTURES_TURN = mat2({turn_x}, {turn_y});

bool textures_is_asphalt(int material, int part) {
	if (material == {asphalt}) return part != PART_FENCE;
	if (part == PART_ELEMENT) return {element_test};
	return part == PART_TERRAIN && ({terrain_test});
}

// `v` on the face's plane, seen along the axis the face looks to
vec2 textures_flat(vec3 v, vec3 facing) {
	if (abs(facing.y) > {steep}) return v.xz;
	return abs(facing.x) > abs(facing.z) ? v.zy : v.xy;
}

// the noise about its mean, in cells of this size; a and b span the pixel
float textures_read(vec2 p, vec2 a, vec2 b, float cell) {
	float scale = 1.0 / (cell * {size});
	return textureGrad({noise}, p * scale, a * scale, b * scale).r - {mean};
}

vec3 surface_shade(vec3 colour, int material, int part, vec3 world, vec3 facing, vec3 eye) {
	if (!textures_is_asphalt(material, part)) return colour;
	// the pixel on the road: `a` away from the eye, `b` across
	float height = dot(facing, eye);
	float far = length(eye);
	vec3 away = normalize(eye - facing * height);
	vec2 a = textures_flat(away * (TEXTURES_PIXEL * far * far / max(abs(height), 1e-4)), facing);
	vec2 b = textures_flat(cross(facing, away) * (TEXTURES_PIXEL * far), facing);
	vec2 p = textures_flat(world, facing);
	vec2 q = TEXTURES_TURN * p;
	vec2 qa = TEXTURES_TURN * a;
	vec2 qb = TEXTURES_TURN * b;
	float grain = {grain_amount} * textures_read(p, a, b, {grain_cell});
{look}	return colour * (1.0 + grain);
}
"""

const FINE := """	grain += {patch_amount} * textures_read(q, qa, qb, {patch_cell});
"""
const CHIPPINGS := """	grain += {stone_lift} * smoothstep({stone_low}, {stone_high}, textures_read(q, qa, qb, {stone_cell}) + {mean});
	grain += {patch_amount} * textures_read(q, qa, qb, {patch_cell});
"""
const WORN := """	grain += {worn_amount} * textures_read(q, qa, qb, {patch_cell});
	grain += {worn_small_amount} * textures_read(q, qa, qb, {worn_cell});
"""


## The noise with its mipmaps, which average the grain away with distance.
static func noise_image() -> Image:
	var noise := FastNoiseLite.new()
	noise.seed = NOISE_SEED
	noise.noise_type = FastNoiseLite.TYPE_VALUE
	noise.frequency = 1.0
	noise.fractal_octaves = NOISE_OCTAVES
	noise.fractal_gain = NOISE_GAIN
	# each octave is twice as wide as the one before
	noise.fractal_lacunarity = 0.5
	var image := noise.get_seamless_image(NOISE_SIZE, NOISE_SIZE)
	image.generate_mipmaps()
	return image


## The step's code for the look LOOK, over `image` (noise_image).
static func code(image: Image) -> String:
	var turn := Vector2.from_angle(PATCH_TURN)
	# the last mipmap is one texel, the mean of them all
	var mean := image.get_data()[-1] / 255.0
	return GLSL.replace("{look}", [FINE, CHIPPINGS, WORN][LOOK - 1]).format({
		"noise": NOISE, "pixel_globals": _pixel_globals(), "size": _real(NOISE_SIZE), "mean": _real(mean),
		"turn_x": "vec2(%s, %s)" % [_real(turn.x), _real(turn.y)],
		"turn_y": "vec2(%s, %s)" % [_real(-turn.y), _real(turn.x)],
		"asphalt": ASPHALT, "element_test": _tests(ASPHALT_ELEMENT), "terrain_test": _tests(ASPHALT_TERRAIN),
		"steep": _real(STEEP), "grain_amount": _real(GRAIN_AMOUNT), "grain_cell": _real(GRAIN_CELL),
		"patch_amount": _real(PATCH_AMOUNT), "patch_cell": _real(PATCH_CELL),
		"stone_lift": _real(STONE_LIFT), "stone_low": _real(STONE_LOW), "stone_high": _real(STONE_HIGH), "stone_cell": _real(STONE_CELL),
		"worn_amount": _real(WORN_AMOUNT), "worn_cell": _real(WORN_CELL), "worn_small_amount": _real(WORN_SMALL_AMOUNT),
	})


static func pixel_name(seat: int) -> String:
	return "textures_%d_pixel" % seat


## Each view's own pixel angle, as TEXTURES_PIXEL.
static func _pixel_globals() -> String:
	var out := PackedStringArray()
	for seat: int in SEATS:
		out.append("#if STAGE_SEAT == %d\nglobal uniform float %s;\n#define TEXTURES_PIXEL %s\n#endif" % [seat, pixel_name(seat), pixel_name(seat)])
	return "\n".join(out)


static func _real(value: float) -> String:
	return "%.6f" % value


## "material == a || material == b".
static func _tests(materials: Array) -> String:
	return " || ".join(materials.map(func(material: int) -> String: return "material == %d" % material))
