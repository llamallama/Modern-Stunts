extends RefCounted
## The track surface step's GLSL (ViewRegistry.set_track_surface): flat flecks
## on asphalt from one read of a small texture, cheap enough for a handheld.

## The original's asphalt grey, on every part but the fence; its dithered
## greys on elements; its other greys on terrain.
const ASPHALT := 19
const ASPHALT_ELEMENT := [22, 23]
const ASPHALT_TERRAIN := [20, 56, 57, 58]

## The flecks' texture: angular cells, each of one random grey. Design choice:
## its size, its seed, a cell's width in texels, and the seam's blend.
const NOISE_SIZE := 512
const NOISE_SEED := 7
const CELL_TEXELS := 5.0
const SEAM := 0.02
## Design choice: a cell's width in world units, the share of the cells that
## are light flecks (as many are dark), and how far they leave the plain grey.
const FLECK_SIZE := 0.045
const FLECK_SHARE := 0.07
const FLECK_TONE := 0.16
## The texture's turn (radians), so its repeats do not follow the road.
const TURN := 0.6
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

vec3 surface_shade(vec3 colour, int material, int part, vec3 world, vec3 facing, vec3 eye) {
	if (!textures_is_asphalt(material, part)) return colour;
	// the pixel on the road: `a` away from the eye, `b` across
	float height = dot(facing, eye);
	float far = length(eye);
	vec3 away = normalize(eye - facing * height);
	vec2 a = textures_flat(away * (TEXTURES_PIXEL * far * far / max(abs(height), 1e-4)), facing);
	vec2 b = textures_flat(cross(facing, away) * (TEXTURES_PIXEL * far), facing);
	mat2 turn = TEXTURES_TURN / {period};
	float grey = textureGrad({noise}, turn * textures_flat(world, facing), turn * a, turn * b).r - {mean};
	// a pixel's change of grey at a cell's edge: random greys lie 1/3 apart
	float edge = max(length(b) / (3.0 * {texel}), 0.02);
	float light = clamp((grey - {limit}) / edge + 0.5, 0.0, 1.0);
	float dark = clamp((-grey - {limit}) / edge + 0.5, 0.0, 1.0);
	return colour * (1.0 + {tone} * (light - dark));
}
"""


## The cells with their mipmaps, which average the flecks away far off.
static func noise_image() -> Image:
	var noise := FastNoiseLite.new()
	noise.seed = NOISE_SEED
	noise.noise_type = FastNoiseLite.TYPE_CELLULAR
	noise.cellular_return_type = FastNoiseLite.RETURN_CELL_VALUE
	noise.fractal_type = FastNoiseLite.FRACTAL_NONE
	noise.frequency = 1.0 / CELL_TEXELS
	var image := noise.get_seamless_image(NOISE_SIZE, NOISE_SIZE, false, false, SEAM)
	image.generate_mipmaps()
	return image


## The step's code over `image` (noise_image).
static func code(image: Image) -> String:
	var turn := Vector2.from_angle(TURN)
	# the last mipmap is one texel, the mean of them all
	var mean := image.get_data()[-1] / 255.0
	return GLSL.format({
		"noise": NOISE, "pixel_globals": _pixel_globals(), "mean": _real(mean),
		"turn_x": "vec2(%s, %s)" % [_real(turn.x), _real(turn.y)],
		"turn_y": "vec2(%s, %s)" % [_real(-turn.y), _real(turn.x)],
		"asphalt": ASPHALT, "element_test": _tests(ASPHALT_ELEMENT), "terrain_test": _tests(ASPHALT_TERRAIN),
		"steep": _real(STEEP), "tone": _real(FLECK_TONE), "limit": _real(0.5 - FLECK_SHARE),
		"texel": _real(FLECK_SIZE / CELL_TEXELS), "period": _real(FLECK_SIZE / CELL_TEXELS * NOISE_SIZE),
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
