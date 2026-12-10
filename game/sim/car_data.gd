class_name CarData
extends RefCounted
## Car definition from a CAR*.RES file's `simd` chunk (restunts SIMD struct),
## parsed anew per race so a car_data filter may change it in place.

var num_gears := 0
var mass := 0
var braking_eff := 0
var idle_rpm := 0
var downshift_rpm := 0
var upshift_rpm := 0
var max_rpm := 0
var gear_ratios := PackedInt32Array()
var knob_points: Array[Vector2i] = []
var aero_resistance := 0
var idle_torque := 0
var torque_curve := PackedByteArray()
var grip := 0
## Grip per surface: 0 air, 1 road, 2 dirt, 3 ice, 4 grass, 5 water.
var surface_grip := PackedInt32Array()
var car_height := 0
## Wheel positions, front first, in physical units (/ 64 for world units).
var wheel_coords: Array[Vector3] = []
## Collision box: half width, height, half length, radius (world units).
var collide_box := Vector4.ZERO
## Air resistance per speed >> 10 (setup_aero_trackdata's td04_aerotable_pl).
var aero_table := PackedInt32Array()
## Dashboard positions in the 320x200 picture. Steering dots: byte pairs (x, y),
## index 0 the straight-ahead mark.
var steering_dots := PackedByteArray()
## Speedometer: centre.y -1 none, 0 digital (spd_points: the 3 digits' places),
## else a needle from the centre to spd_points[2 * i], [2 * i + 1].
var spd_center := Vector2i.ZERO
var spd_num_points := 0
var spd_points := PackedByteArray()
var rev_center := Vector2i.ZERO
var rev_num_points := 0
var rev_points := PackedByteArray()
## Both needles' palette index, the low byte of SIMD word 0xAE. The original
## never reads it. Modded Stunts does, and stock cars hold 16, which is white.
var needle_color := 0


## The most gears a car has; gear_ratios and knob_points hold neutral at 0 too.
const MAX_GEARS := 6
## The SIMD chunk's size (the last field, rev_points, ends at 772).
const SIMD_SIZE := 772


## Null when `simd` is too short or the mass is 0 (update_car_speed divides by
## it). num_gears is kept to 1..MAX_GEARS: more index past the gear tables.
static func parse(simd: PackedByteArray) -> CarData:
	if simd.size() < SIMD_SIZE or simd.decode_u16(2) == 0:
		return null
	var c := CarData.new()
	c.num_gears = clampi(simd[0], 1, MAX_GEARS)
	c.mass = simd.decode_u16(2)  # the asm divides by it unsigned
	c.braking_eff = simd.decode_s16(4)
	c.idle_rpm = simd.decode_u16(6)  # the asm compares the rpm fields unsigned (jb, jbe, jnb)
	c.downshift_rpm = simd.decode_u16(8)
	c.upshift_rpm = simd.decode_u16(10)
	c.max_rpm = simd.decode_u16(12)
	for i in 7:
		c.gear_ratios.append(simd.decode_u16(14 + i * 2))
		c.knob_points.append(Vector2i(simd.decode_s16(28 + i * 4), simd.decode_s16(30 + i * 4)))
	c.aero_resistance = simd.decode_s16(56)
	c.idle_torque = simd[58]
	# 104 entries, but update_car_speed reads rpm >> 7 (up to 511) on past them
	c.torque_curve = simd.slice(59, 59 + 512)
	c.torque_curve.resize(512)
	c.grip = simd.decode_s16(164)
	c.needle_color = simd[0xAE]
	for i in 6:  # update_grip indexes SIMD.sliding by the surface type, water (5) included
		c.surface_grip.append(simd.decode_u16(180 + i * 2))
	c.collide_box = Vector4(simd.decode_s16(200), simd.decode_s16(202), simd.decode_s16(204), simd.decode_s16(206))
	c.car_height = simd.decode_s16(208)
	for i in 4:
		var o := 210 + i * 6
		c.wheel_coords.append(Vector3(simd.decode_s16(o), simd.decode_s16(o + 2), simd.decode_s16(o + 4)))
	c.steering_dots = simd.slice(234, 296)
	c.spd_center = Vector2i(simd.decode_s16(296), simd.decode_s16(298))
	c.spd_num_points = simd.decode_s16(300)
	c.spd_points = simd.slice(302, 510)
	c.rev_center = Vector2i(simd.decode_s16(510), simd.decode_s16(512))
	c.rev_num_points = simd.decode_s16(514)
	c.rev_points = simd.slice(516, 772)
	c.rebuild_tables()
	return c


static func load_car(dir: String, id: String) -> CarData:
	var res := ResFile.load_file(dir.path_join("CAR%s.RES" % id.to_upper()))
	if res == null or not res.chunks.has("simd"):
		return null
	return parse(res.chunks["simd"])


## Every value as bytes, to tell whether a car_data filter changed any.
func fingerprint() -> PackedByteArray:
	var values := []
	for p in get_property_list():
		if p.usage & PROPERTY_USAGE_SCRIPT_VARIABLE:
			values.append(get(p.name))
	return var_to_bytes(values)


## aero_table again from aero_resistance, for a car_data filter that changes it.
func rebuild_tables() -> void:
	aero_table = PackedInt32Array()
	for i in 64:
		aero_table.append((aero_resistance * i * i) >> 9)
