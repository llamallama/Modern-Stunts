class_name CarData
extends RefCounted
## Car definition from the `simd` chunk of a CAR*.RES file (restunts SIMD struct). A race's cars are
## parsed anew for it, so a plugin's car_data filter (SimRegistry.filter_car) may change them in place.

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
## Grip per wheel surface type: index 0 is air, 1 road, 2 dirt, 3 ice, 4 grass, 5 water.
var surface_grip := PackedInt32Array()
var car_height := 0
## Wheel positions in physical units, front wheels first; divide by 64 for world units.
var wheel_coords: Array[Vector3] = []
## Collision box: half width, height, half length, bounding radius (world units).
var collide_box := Vector4.ZERO
## Air resistance per speed >> 10, built as setup_aero_trackdata (seg001.asm) builds td04_aerotable_pl.
var aero_table := PackedInt32Array()
## Dashboard data (SIMD steeringdots ... revpoints): positions in the 320x200 picture.
## steeringdots: byte pairs (x, y), index 0 is the straight-ahead mark.
var steering_dots := PackedByteArray()
## Speedometer: centre.y == -1 means none, 0 digital (spd_points are the three digit
## positions), else an analog needle from the centre to spd_points[2 * i], [2 * i + 1].
var spd_center := Vector2i.ZERO
var spd_num_points := 0
var spd_points := PackedByteArray()
var rev_center := Vector2i.ZERO
var rev_num_points := 0
var rev_points := PackedByteArray()


## The most gears gear_ratios and knob_points hold (index 0 is neutral); vanilla cars have up to 6.
const MAX_GEARS := 6
## The SIMD chunk's size (the last field, rev_points, ends at 772).
const SIMD_SIZE := 772


## Null when `simd` is shorter than the chunk. num_gears is kept to 1..MAX_GEARS (a custom car with
## more would index past the gear tables; the original reads on into the next fields).
static func parse(simd: PackedByteArray) -> CarData:
	if simd.size() < SIMD_SIZE:
		return null
	var c := CarData.new()
	c.num_gears = clampi(simd[0], 1, MAX_GEARS)
	c.mass = simd.decode_s16(2)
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
	# 104 entries, but update_car_speed indexes it with rpm >> 7 (up to 511), reading on into the car data
	c.torque_curve = simd.slice(59, 59 + 512)
	c.torque_curve.resize(512)
	c.grip = simd.decode_s16(164)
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
	for i in 64:
		c.aero_table.append((c.aero_resistance * i * i) >> 9)
	return c


static func load_car(dir: String, id: String) -> CarData:
	var res := ResFile.load_file(dir.path_join("CAR%s.RES" % id.to_upper()))
	if res == null or not res.chunks.has("simd"):
		return null
	return parse(res.chunks["simd"])


## Every value as bytes, to tell whether a plugin's car_data filter changed any (SimRegistry).
func fingerprint() -> PackedByteArray:
	var values := []
	for p in get_property_list():
		if p.usage & PROPERTY_USAGE_SCRIPT_VARIABLE:
			values.append(get(p.name))
	return var_to_bytes(values)


## aero_table again from aero_resistance, as parse builds it (a car_data filter that changes the air
## resistance calls this).
func rebuild_tables() -> void:
	aero_table = PackedInt32Array()
	for i in 64:
		aero_table.append((aero_resistance * i * i) >> 9)
