extends RefCounted
## The track surface step's GLSL (ViewRegistry.set_track_surface): flat flecks
## on asphalt, crumbs on dirt, grit or cracks on ice, blades on grass, and
## waves on water, from a small texture of shapes and one of random numbers.

## The original's asphalt grey, and on terrain the greys of the Destruction
## derby plugin's hills. The see-through mesh on road pieces stays plain.
const ASPHALT := 19
const ASPHALT_TERRAIN := [20, 56, 57, 58]
## The original's dirt road, and the browns of the derby's gravel hills, which
## bridges, signs and the windmill use too. The road's markings stay plain.
const DIRT := 25
const DIRT_TERRAIN := [27, 32, 26, 113]
## The original's ice road, which nothing else uses. Its markings stay plain.
const ICE := 28
## The flat ground, and the greens of hills and the highway's strip.
const GRASS := 16
const GRASS_FIRST := 101
const GRASS_LAST := 105
## The lakes, the only faces of this material.
const WATER := 100
## The terrain shape that is water all over: ice on its tile shows cracks.
const LAKE := "lake"

## The texture's layers, each TEXTURE_SIZE texels wide.
enum Layer { FLECKS, CRUMBS, GRIT, CRACKS, GRASS, WATER }
const TEXTURE_SIZE := 1024
## The layers drawn as pictures: white and black shapes on mid grey, and for
## water the height of its waves, with every grey equally common.
const PICTURES := {Layer.GRIT: "grit.png", Layer.CRACKS: "cracks.png", Layer.GRASS: "grass.png", Layer.WATER: "water.png"}

## The flecks: angular cells, each of one random grey. Design choice: their
## seed, a cell's width in texels, and the seam's blend.
const NOISE_SEED := 7
const CELL_TEXELS := 8.0
const SEAM := 0.02
## Design choice: a cell's width in world units, the share of the cells that
## are light flecks (as many are dark), and how far they leave the plain grey.
const FLECK_SIZE := 0.011
const FLECK_SHARE := 0.17
const FLECK_TONE := 0.12

## Design choice: the crumbs' seed, how many shapes they share, how many lie
## in a cluster, how many clusters there are, and a cluster's spread in texels.
const CRUMB_SEED := 7
const CRUMB_SHAPES := 96
const CLUSTER_CRUMBS := 40
const CLUSTERS := 500
const CLUSTER_SPREAD := 70.0
## Design choice: a crumb's middle and largest radius in texels, how much the
## radii vary, its number of sides, and the share of the shapes that are dark.
const CRUMB_RADIUS := 1.5
const CRUMB_RADIUS_MAX := 6.5
const CRUMB_SPREAD := 0.45
const CRUMB_SIDES := 6
const CRUMB_DARK := 0.65
## Design choice: a texel's width in world units, and how far the crumbs leave
## the plain brown.
const CRUMB_TEXEL := 0.0027
const CRUMB_TONE := 0.13

## Design choice: a texel's width in world units in the grit and the cracks,
## and how far each shape goes to white, to grey stone, and to clear blue ice.
const GRIT_TEXEL := 0.0022
const CRACK_TEXEL := 0.0022
const ICE_WHITE := Vector3(0.164, 0.164, 0.164)
const GRIT_DARK := Vector3(-0.30, -0.29, -0.24)
const CLEAR_DARK := Vector3(-0.34, -0.13, -0.03)
## Design choice: a texel's width in world units on grass, and how far its
## shapes leave the plain green: to sunlit yellow-green, and to deep green.
const GRASS_TEXEL := 0.012
const GRASS_LIGHT := Vector3(0.22, 0.12, 0.10)
const GRASS_DARK := Vector3(-0.16, -0.12, -0.10)
## Design choice: a texel's width in world units on water, the share of the
## waves that is light (as much is dark), and how far each leaves the blue.
const WATER_TEXEL := 0.003
const WATER_SHARE := 0.25
const WATER_LIGHT := Vector3(0.0, 0.10, 0.04)
const WATER_DARK := Vector3(0.0, -0.14, -0.10)
## Design choice: the sky's colour at the horizon and straight overhead.
const SKY_HORIZON := Vector3(214.0, 248.0, 255.0) / 255.0
const SKY_OVERHEAD := Vector3(10.0, 95.0, 200.0) / 255.0

## Half a wave in water.png is 21 texels across, from the lowest grey to white.
const WATER_SLOPE := 1.0 / 21.0
## Design choice: how fast the waves move, in world units a second.
const WATER_SPEED := 0.08
## Design choice: the seconds in which the waves' colours fade out and back, and
## how much of them goes. Light parts fade while the dark ones return.
const WATER_FADE_TIME := 5.0
const WATER_FADE := 0.8
## Design choice: how much of a fade each area puts between two places.
const WATER_FADE_SPREAD := Vector2(0.5, 0.5)
## Design choice: how far, in world units, the areas push the waves aside, so
## that no two repeats look the same.
const WATER_BEND := 0.16
## Design choice: the widths in world units of the large and small areas, which
## bend patches' edges and waves, and make grass and water lighter and darker.
const AREA_WIDTHS := Vector2(2.6, 1.1)
## Design choice: how far each moves the greys of the blades and the waves.
const DRIFT_SHARES := Vector2(0.32, 0.18)
## The most they move together: less than the 0.25 at which a shape starts, so
## that close up the colour between the shapes of grass and water stays plain.
const DRIFT_LIMIT := 0.22
## Design choice: the width in world units of a patch with its own shift of the
## layer, and how far the areas bend its edges, in patches.
const PATCH_WIDTH := 1.4
const PATCH_BEND := 0.35
## Design choice: the width in world units of the rags along a patch's edge,
## so that a shape which the edge cuts ends in no straight line.
const RAG_WIDTH := 0.05

## The texture's turn (radians), so its repeats do not follow the road.
const TURN := 0.6

const TEXTURE := "textures_layers"
## The random numbers that the areas and patches read, two in each texel.
## Design choice: seed and side, a power of two. Rags repeat every 25.6 units.
const RANDOM := "textures_random_numbers"
const RANDOM_SIZE := 512
const RANDOM_SEED := 7
## How far the waves have moved, as a share of their picture.
const WATER_SHIFT := "textures_water_shift"
## How far the waves are through a fade, from 0 to 1.
const WATER_PHASE := "textures_water_phase"
## The race's view and a seat view (STAGE_SEAT), each with its pixel angle.
const SEATS := [0, 1]
## The lake tiles, a bit per tile: a row from the south is one int of an ivec4.
const LAKE_ROWS := 4
const LAKE_GLOBALS := 8
## The pixel angle before a view's first picture: 900 lines at fov 65.
const START_PIXEL := 0.0014

const GLSL := """
global uniform sampler2DArray {texture} : repeat_enable, filter_linear_mipmap_anisotropic;
global uniform sampler2D {random} : repeat_enable, filter_linear;
{pixel_globals}
{lake_globals}
global uniform float {water_shift};
global uniform float {water_phase};
const mat2 TEXTURES_TURN = mat2({turn_x}, {turn_y});

// how one layer of the texture draws
struct TexturesLook {
	float layer;
	float texel; // its width in world units
	float mean; // the layer's mean grey
	float limit; // how far from the mean a shape starts
	float slope; // the change of grey per texel at a shape's edge
	vec3 light; // how far a light shape leaves the face's colour
	vec3 dark; // the same for a dark shape
	bool shifts; // each patch shifts the layer its own way, which cuts shapes
	float bend; // how far the areas push the shapes aside, in world units
	bool drifts; // the areas make the shapes lighter and darker
	bool moves; // the shapes move and fade with the race's clock
};
// two random numbers from -1 to 1 for a whole-number place
vec2 textures_random(ivec2 at) {
	return texelFetch({random}, at & ivec2({random_last}), 0).rg * 2.0 - 1.0;
}

// two sets of random numbers one unit apart, blended in between: the linear
// filter blends texel centres, so a smoothstep offset gives the smooth blend
vec2 textures_areas(vec2 at) {
	vec2 f = smoothstep(0.0, 1.0, fract(at));
	return texture({random}, (floor(at) + f + 0.5) / {random_size}).rg * 2.0 - 1.0;
}

// the large and small areas at a place
vec2 textures_both_areas(vec2 at) {
	return vec2(textures_areas(TEXTURES_TURN * at / {area_large}).x, textures_areas(at * TEXTURES_TURN / {area_small}).x);
}

// how far the layer is shifted at a place: another way in each patch, so that
// its shapes do not repeat; the areas bend the patches' edges, which are ragged
vec2 textures_patch_shift(vec2 at, vec2 areas) {
	vec2 rag = textures_areas(at / {rag}) * {rag};
	ivec2 patch_at = ivec2(floor((at + rag) / {patch} + {patch_bend} * areas));
	return textures_random(patch_at);
}

// the last four: shifts, bend, drifts, moves; a shift would cut the long cracks
const TexturesLook TEXTURES_FLECKS = TexturesLook({flecks}, true, 0.0, false, false);
const TexturesLook TEXTURES_CRUMBS = TexturesLook({crumbs}, true, 0.0, false, false);
const TexturesLook TEXTURES_GRIT = TexturesLook({grit}, true, 0.0, false, false);
const TexturesLook TEXTURES_CRACKS = TexturesLook({cracks}, false, 0.0, false, false);
const TexturesLook TEXTURES_GRASS = TexturesLook({grass}, true, 0.0, true, false);
const TexturesLook TEXTURES_WATER = TexturesLook({water}, false, {water_bend}, true, true);

bool textures_is_asphalt(int material, int part) {
	return {asphalt_test};
}

bool textures_is_dirt(int material, int part) {
	return {dirt_test};
}

bool textures_is_ice(int material) {
	return {ice_test};
}

bool textures_is_grass(int material) {
	return {grass_test};
}

bool textures_is_water(int material) {
	return {water_test};
}

// whether the tile under `world` is a lake
bool textures_is_on_water(vec3 world) {
	ivec4 rows[{lake_count}] = ivec4[{lake_count}]({lake_names});
	ivec2 tile = clamp(ivec2(floor(vec2(world.x, -world.z) / {tile})), ivec2(0), ivec2({last_tile}));
	return ((rows[tile.y / {lake_rows}][tile.y % {lake_rows}] >> tile.x) & 1) == 1;
}

// `v` on the face's plane, seen along the axis nearest the face's normal
vec2 textures_flat(vec3 v, vec3 facing) {
	vec3 size = abs(facing);
	if (size.y >= max(size.x, size.z)) return v.xz;
	return size.x > size.z ? v.zy : v.xy;
}

vec3 surface_shade(vec3 colour, int material, int part, vec3 world, vec3 facing, vec3 eye) {
	TexturesLook look;
	if (textures_is_grass(material)) look = TEXTURES_GRASS;
	else if (textures_is_asphalt(material, part)) look = TEXTURES_FLECKS;
	else if (textures_is_dirt(material, part)) look = TEXTURES_CRUMBS;
	else if (textures_is_water(material)) look = TEXTURES_WATER;
	else if (textures_is_ice(material)) look = textures_is_on_water(world) ? TEXTURES_CRACKS : TEXTURES_GRIT;
	else return colour;
	// the pixel on the road: `a` away from the eye, `b` across
	float height = dot(facing, eye);
	float far = length(eye);
	vec3 away = normalize(eye - facing * height);
	vec2 a = textures_flat(away * (TEXTURES_PIXEL * far * far / max(abs(height), 1e-4)), facing);
	vec2 b = textures_flat(cross(facing, away) * (TEXTURES_PIXEL * far), facing);
	mat2 turn = TEXTURES_TURN / (look.texel * {size});
	vec2 place = textures_flat(world, facing);
	vec2 shift = vec2(0.0);
	float drift = 0.0;
	vec2 areas = vec2(0.0);
	if (look.shifts || look.drifts) {
		areas = textures_both_areas(place);
		if (look.shifts) shift = textures_patch_shift(place, areas);
		if (look.drifts) drift = clamp(dot(areas, {drift_shares}), -{drift_limit}, {drift_limit});
		place += areas * look.bend;
	}
	if (look.moves) shift.y += {water_shift}; // across the waves
	vec3 at = vec3(turn * place + shift, look.layer);
	float grey = textureGrad({texture}, at, turn * a, turn * b).r - look.mean + drift;
	float edge = max(length(b) / look.texel * look.slope, 0.02);
	float light = clamp((grey - look.limit) / edge + 0.5, 0.0, 1.0);
	float dark = clamp((-grey - look.limit) / edge + 0.5, 0.0, 1.0);
	// far off the two cancel out, which leaves the plain colour
	float shape = light - dark;
	if (look.moves) {
		float fade = sin({tau} * ({water_phase} + dot(areas, {fade_spread})));
		shape *= 1.0 - {water_fade} * (0.5 + 0.5 * (shape > 0.0 ? fade : -fade));
	}
	return colour * (1.0 + max(shape, 0.0) * look.light + max(-shape, 0.0) * look.dark);
}
"""


## The texture's layers, `pictures` by Layer among them, with their mipmaps,
## which average the shapes away far off.
static func layer_images(pictures: Dictionary) -> Array[Image]:
	var layers: Array[Image] = [_fleck_image(), _crumb_image(), pictures[Layer.GRIT], pictures[Layer.CRACKS], pictures[Layer.GRASS], pictures[Layer.WATER]]
	for image in layers:
		image.generate_mipmaps()
	return layers


## RANDOM_SIZE texels a side of random bytes in two channels.
static func random_image() -> Image:
	var rng := RandomNumberGenerator.new()
	rng.seed = RANDOM_SEED
	var bytes := PackedByteArray()
	bytes.resize(RANDOM_SIZE * RANDOM_SIZE * 2)
	for offset: int in range(0, bytes.size(), 4):
		bytes.encode_u32(offset, rng.randi())
	return Image.create_from_data(RANDOM_SIZE, RANDOM_SIZE, false, Image.FORMAT_RG8, bytes)


static func _fleck_image() -> Image:
	var noise := FastNoiseLite.new()
	noise.seed = NOISE_SEED
	noise.noise_type = FastNoiseLite.TYPE_CELLULAR
	noise.cellular_return_type = FastNoiseLite.RETURN_CELL_VALUE
	noise.fractal_type = FastNoiseLite.FRACTAL_NONE
	noise.frequency = 1.0 / CELL_TEXELS
	return noise.get_seamless_image(TEXTURE_SIZE, TEXTURE_SIZE, false, false, SEAM)


## Black and white crumbs in clusters on mid grey.
static func _crumb_image() -> Image:
	var rng := RandomNumberGenerator.new()
	rng.seed = CRUMB_SEED
	var shapes: Array[Image] = []
	for i in CRUMB_SHAPES:
		shapes.append(_crumb_shape(rng, Color.BLACK if i < CRUMB_SHAPES * CRUMB_DARK else Color.WHITE))
	var image := Image.create_empty(TEXTURE_SIZE, TEXTURE_SIZE, false, Image.FORMAT_LA8)
	image.fill(Color(0.5, 0.5, 0.5))
	for cluster in CLUSTERS:
		var middle := Vector2(rng.randf(), rng.randf()) * TEXTURE_SIZE
		for crumb in CLUSTER_CRUMBS:
			var offset := Vector2(rng.randfn(), rng.randfn()) * CLUSTER_SPREAD
			_lay(image, shapes[rng.randi() % CRUMB_SHAPES], Vector2i(middle + offset))
	image.convert(Image.FORMAT_L8)
	return image


## `shape` onto `image` at `at`, carried over each edge that it crosses.
static func _lay(image: Image, shape: Image, at: Vector2i) -> void:
	var from := Vector2i(posmod(at.x, TEXTURE_SIZE), posmod(at.y, TEXTURE_SIZE))
	var over := from + shape.get_size() - image.get_size()
	for x: int in [from.x, from.x - TEXTURE_SIZE] if over.x > 0 else [from.x]:
		for y: int in [from.y, from.y - TEXTURE_SIZE] if over.y > 0 else [from.y]:
			image.blend_rect(shape, Rect2i(Vector2i.ZERO, shape.get_size()), Vector2i(x, y))


## One angular crumb, see-through round its sides.
static func _crumb_shape(rng: RandomNumberGenerator, tone: Color) -> Image:
	var radius := minf(CRUMB_RADIUS * exp(rng.randfn(0.0, CRUMB_SPREAD)), CRUMB_RADIUS_MAX)
	# each side as its normal, scaled so that a point on the side gives 1
	var sides := PackedVector2Array()
	for i in CRUMB_SIDES:
		var angle := TAU * (i + rng.randf()) / CRUMB_SIDES
		sides.append(Vector2.from_angle(angle) / (radius * rng.randf_range(0.7, 1.2)))
	var half := ceili(radius * 2.0)
	var image := Image.create_empty(half * 2 + 1, half * 2 + 1, false, Image.FORMAT_LA8)
	for y in image.get_height():
		for x in image.get_width():
			var reach := 0.0
			for side in sides:
				reach = maxf(reach, side.dot(Vector2(x - half, y - half)))
			# the side runs through the middle of a ramp one texel wide
			image.set_pixel(x, y, Color(tone, clampf((1.0 - reach) * radius + 0.5, 0.0, 1.0)))
	return image


## The sky's GLSL: from the horizon's colour to the overhead one, quickly at
## first, by the ray's height.
static func sky_code() -> String:
	return """
vec3 sky_shade(vec3 colour, vec3 ray) {
	return mix(%s, %s, sqrt(max(ray.y, 0.0)));
}
""" % [_vec3(SKY_HORIZON), _vec3(SKY_OVERHEAD)]


## The step's code over `layers` (layer_images), `on` holding each option's
## value by its key.
static func code(layers: Array[Image], on: Dictionary) -> String:
	var turn := Vector2.from_angle(TURN)
	var lakes := range(LAKE_GLOBALS).map(lake_name)
	return GLSL.format({
		"texture": TEXTURE, "random": RANDOM, "random_size": _real(RANDOM_SIZE), "random_last": RANDOM_SIZE - 1,
		"pixel_globals": _pixel_globals(), "size": _real(TEXTURE_SIZE),
		"lake_globals": "\n".join(lakes.map(func(id: String) -> String: return "global uniform ivec4 %s;" % id)),
		"lake_names": ", ".join(lakes), "lake_count": LAKE_GLOBALS, "lake_rows": LAKE_ROWS,
		"tile": _real(TrackView.TILE), "last_tile": Track.SIZE - 1,
		"turn_x": "vec2(%s, %s)" % [_real(turn.x), _real(turn.y)],
		"turn_y": "vec2(%s, %s)" % [_real(-turn.y), _real(turn.x)],
		"flecks": _fleck_look(layers[Layer.FLECKS]),
		"crumbs": _drawn_look(Layer.CRUMBS, layers, CRUMB_TEXEL, Vector3.ONE * CRUMB_TONE, Vector3.ONE * -CRUMB_TONE),
		"grit": _drawn_look(Layer.GRIT, layers, GRIT_TEXEL, ICE_WHITE, GRIT_DARK),
		"cracks": _drawn_look(Layer.CRACKS, layers, CRACK_TEXEL, ICE_WHITE, CLEAR_DARK),
		"grass": _drawn_look(Layer.GRASS, layers, GRASS_TEXEL, GRASS_LIGHT, GRASS_DARK),
		"water": _look(Layer.WATER, WATER_TEXEL, _mean(layers[Layer.WATER]), 0.5 - WATER_SHARE, WATER_SLOPE, WATER_LIGHT, WATER_DARK),
		"water_bend": _real(WATER_BEND), "water_shift": WATER_SHIFT,
		"water_phase": WATER_PHASE, "water_fade": _real(WATER_FADE), "tau": _real(TAU),
		"fade_spread": "vec2(%s, %s)" % [_real(WATER_FADE_SPREAD.x), _real(WATER_FADE_SPREAD.y)],
		"area_large": _real(AREA_WIDTHS.x), "area_small": _real(AREA_WIDTHS.y),
		"drift_shares": "vec2(%s, %s)" % [_real(DRIFT_SHARES.x), _real(DRIFT_SHARES.y)],
		"patch": _real(PATCH_WIDTH), "patch_bend": _real(PATCH_BEND), "rag": _real(RAG_WIDTH),
		"drift_limit": _real(DRIFT_LIMIT),
		"asphalt_test": _test(ASPHALT, ASPHALT_TERRAIN) if on["road"] else "false",
		"dirt_test": _test(DIRT, DIRT_TERRAIN) if on["dirt"] else "false",
		"ice_test": "material == %d" % ICE if on["ice"] else "false",
		"grass_test": "material == %d || (material >= %d && material <= %d)" % [GRASS, GRASS_FIRST, GRASS_LAST] if on["grass"] else "false",
		"water_test": "material == %d" % WATER if on["water"] else "false",
	})


## The flecks' TexturesLook: random greys, which lie 1/3 apart on average.
static func _fleck_look(image: Image) -> String:
	var limit := 0.5 - FLECK_SHARE
	return _look(Layer.FLECKS, FLECK_SIZE / CELL_TEXELS, _mean(image), limit, 1.0 / 3.0, Vector3.ONE * FLECK_TONE, Vector3.ONE * -FLECK_TONE)


## A TexturesLook of black and white shapes on mid grey: an edge is half the
## range high, and the limit is halfway up it.
static func _drawn_look(layer: Layer, layers: Array[Image], texel: float, light: Vector3, dark: Vector3) -> String:
	return _look(layer, texel, _mean(layers[layer]), 0.25, 0.5, light, dark)


## The arguments of the GLSL's TexturesLook, up to its `shifts`.
static func _look(layer: Layer, texel: float, mean: float, limit: float, slope: float, light: Vector3, dark: Vector3) -> String:
	var numbers := [layer, texel, mean, limit, slope].map(_real)
	return ", ".join(numbers + [_vec3(light), _vec3(dark)])


## WATER_SHIFT's value at `time` on the race's clock. It starts again at 0 where
## the picture repeats, which keeps it precise.
static func water_shift(time: float) -> float:
	return fposmod(time * WATER_SPEED / (WATER_TEXEL * TEXTURE_SIZE), 1.0)


## WATER_PHASE's value at `time` on the race's clock.
static func water_phase(time: float) -> float:
	return fposmod(time / WATER_FADE_TIME, 1.0)


static func lake_name(index: int) -> String:
	return "textures_lake_%d" % index


## The values of the lake globals for a frame's track_drawings.
static func lake_tiles(drawings: Array) -> Array[Vector4i]:
	var out: Array[Vector4i] = []
	out.resize(LAKE_GLOBALS)
	for drawing: Dictionary in drawings:
		if drawing["shape_name"] != LAKE:
			continue
		var at: Vector3 = drawing["transform"].origin / TrackView.TILE
		var row := floori(-at.z)
		out[row / LAKE_ROWS][row % LAKE_ROWS] |= 1 << floori(at.x)
	return out


static func pixel_name(seat: int) -> String:
	return "textures_%d_pixel" % seat


## Each view's own pixel angle, as TEXTURES_PIXEL.
static func _pixel_globals() -> String:
	var out := PackedStringArray()
	for seat: int in SEATS:
		out.append("#if STAGE_SEAT == %d\nglobal uniform float %s;\n#define TEXTURES_PIXEL %s\n#endif" % [seat, pixel_name(seat), pixel_name(seat)])
	return "\n".join(out)


## The last mipmap is one texel, the mean of them all.
static func _mean(image: Image) -> float:
	return image.get_data()[-1] / 255.0


static func _real(value: float) -> String:
	return "%.6f" % value


static func _vec3(value: Vector3) -> String:
	return "vec3(%s, %s, %s)" % [_real(value.x), _real(value.y), _real(value.z)]


## GLSL: the face is of `anywhere`, or is terrain of one of `terrain`.
static func _test(anywhere: int, terrain: Array) -> String:
	var tests := " || ".join(terrain.map(func(material: int) -> String: return "material == %d" % material))
	return "material == %d || (part == PART_TERRAIN && (%s))" % [anywhere, tests]
