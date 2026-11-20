class_name CameraRig
extends RefCounted
## `cameramode` 0 cockpit, 1 trackside, 2 chase, 3 track camera: update_frame
## (seg003), sub_2298C (seg005), init_game_state (seg001); whole world units.

const MODES := 4
## Defaults of custom_camera_distance, _azimuth_angle, _elevation_angle.
const DISTANCE := 210
const AZIMUTH := 464
const ELEVATION := 80

var mode := 0
## `dashb_toggle`, in every camera mode.
var dashboard_on := true
## state.game_vec1[i]: car i's trackside camera (0 the player, 1 the opponent).
var vecs: Array[Vector3i] = [Vector3i.ZERO, Vector3i.ZERO]
## state.field_3F7[i]: car i's track camera (mode 3).
var paths: Array[int] = [0, 0]
var vec1: Vector3i:
	get:
		return vecs[0]
var path_index: int:
	get:
		return paths[0]
## word_44D20: added to track cameras' height; only the replay screen sets it.
var path_height := 0
var distance := DISTANCE
var azimuth := AZIMUTH
var elevation := ELEVATION
var _map: TrackMap
## A seat view's rig takes cameras, path_height and map from the race's
## (follow_source) and keeps its own mode and chase settings; else null.
var source: CameraRig


func start_game() -> void:
	mode = 0
	dashboard_on = true


## init_game_state's game_vec1 and field_3F7.
func reset(map: TrackMap) -> void:
	_map = map if map != null and map.setup_error == 0 else null
	paths = [0, 0]
	if _map == null:
		return
	var vm := map.vm
	var angle := vm.get_var("track_angle")
	var col := vm.get_byte("startcol2")
	var row := vm.get_byte("startrow2")
	var hill := TrackMap.PLATEAU_HEIGHT if vm.get_byte("hillFlag") != 0 else 0
	var beside_x := BtoVm.multiply_and_scale(BtoVm.sin_fast(angle + 0x300), 0x200)
	var behind_x := BtoVm.multiply_and_scale(BtoVm.sin_fast(angle + 0x200), 0x1000)
	var beside_z := BtoVm.multiply_and_scale(BtoVm.cos_fast(angle + 0x300), 0x200)
	var behind_z := BtoVm.multiply_and_scale(BtoVm.cos_fast(angle + 0x200), 0x1000)
	var start := Vector3i((col << 10) + behind_x + beside_x, hill + 0x3C0, vm.table_s16("trackpos", row) + behind_z + beside_z)
	vecs = [start, start]


## sub_2298C, each tick after player_op and opponent_op; aims at the guide
## point unless off path, crashed, past it, or (player, human) going back.
func step(cars: Array[CarSim]) -> void:
	if _map == null:
		return
	for i in mini(cars.size(), 2):
		_step_car(cars[i], i)


func _step_car(sim: CarSim, i: int) -> void:
	var car := car_position(sim)
	var guide := sim.guide
	var target := car
	var on_path := not (((i == 0 or sim.human) and (guide.state45b != 0 or guide.state45c != 0)) or guide.field_b6 != 0 or sim.crash_state != 0 \
			or guide.path_index == TrackGuide.NONE or (guide.direction > 0x80 and guide.direction < 0x380))
	if on_path:
		target = guide.point
	var vec1 := vecs[i]
	var dy := vec1.y - (car.y + 0x10E)
	if dy != 0:
		vec1.y -= clampi(dy, -30, 30)
	var angle := BtoVm.polar_angle(target.x - vec1.x, target.z - vec1.z)
	var far := BtoVm.polar_radius(car.x - vec1.x, car.z - vec1.z)
	if far > 0x1C2:
		var move := mini(far - 0x1C2, 0x78 if sim.state.fps == 20 else 0xF0)
		vec1.x += BtoVm.multiply_and_scale(move, BtoVm.sin_fast(angle))
		vec1.z += BtoVm.multiply_and_scale(move, BtoVm.cos_fast(angle))
	vecs[i] = vec1
	if sim.state.game_frame % (sim.state.fps >> 1) == 0:
		var best := 10000
		var vm := _map.vm
		for k in vm.get_byte("byte_4616E"):
			var px := vm.far_s16("trackdata9", k * 6)
			var pz := vm.far_s16("trackdata9", k * 6 + 4)
			var dx := px - car.x
			var dz := pz - car.z
			if absi(dx) < best and absi(dz) < best:
				var r := BtoVm.polar_radius(dx, dz)
				if r < best:
					paths[i] = k
					best = r


func follow_source() -> void:
	if source != null:
		vecs = source.vecs
		paths = source.paths
		path_height = source.path_height
		_map = source._map


## car_posWorld1 >> 6.
static func car_position(sim: CarSim) -> Vector3i:
	var b := sim.wheels.body
	return Vector3i(floori(b.x) >> 6, floori(b.y) >> 6, floori(b.z) >> 6)


## update_frame's camera for modes 1-3: heading counted to the left, pitch up
## positive, no roll; it looks at 0x32 above the car.
func pose(sim: CarSim, i := 0) -> Dictionary:
	follow_source()
	var car := car_position(sim)
	var cam := vecs[i]
	if mode == 2:
		# mat_rot_zxy(-car_rotate.z, -car_rotate.y, -car_rotate.x, 0)
		var w := sim.wheels
		var to_back := Mat14.mul_vector(Vector3i(0, 0, 0x4000), Mat14.rot_zxy(-w.rot_z, -w.rot_x, sim.heading_units))
		var turn := BtoVm.polar_angle(to_back.x, to_back.z) - azimuth
		cam = car + Mat14.mul_vector(Vector3i(0, 0, distance), Mat14.rot_zxy(0, -elevation, turn))
	elif mode == 3:
		var vm := _map.vm
		var k := paths[i]
		cam = Vector3i(vm.far_s16("trackdata9", k * 6), vm.far_s16("trackdata9", k * 6 + 2) + path_height + 0x5A, vm.far_s16("trackdata9", k * 6 + 4))
	# kept above the terrain and 12 above the plane under it
	var hit := _map.probe3(cam, cam, false)  # a view query: no plugin code
	if cam.y < hit.terrain_height:
		cam.y = hit.terrain_height
	if hit.low_flag:
		var above := _map.height_above(hit, cam.x, cam.y, cam.z)
		if above < 0xC:
			cam += _lift(sim, hit, 0xC - above)
	var dx := car.x - cam.x
	var dz := car.z - cam.z
	var heading := (-BtoVm.polar_angle(dx, dz)) & 0x3FF
	var pitch := BtoVm.polar_angle(car.y - cam.y + 0x32, BtoVm.polar_radius(dx, dz)) & 0x3FF
	if pitch >= 0x200:
		pitch -= 0x400
	return {"pos": cam, "heading": heading, "pitch": pitch}


## plane_rotate_op of (0, n, 0) (its yaw step leaves it alone); without a
## plane, the last car matrix (mat_unk).
func _lift(sim: CarSim, hit: TrackMap.Hit, n: int) -> Vector3i:
	var up := Vector3i(0, n, 0)
	if hit.plane >= _map.planes.size():
		return Mat14.mul_vector(up, Mat14.rot_zxy(-sim.wheels.rot_z, -sim.wheels.rot_x, sim.heading_units))
	return Mat14.mul_vector(up, _map.planes[hit.plane].matrix)
