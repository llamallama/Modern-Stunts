class_name IntroDrive
extends RefCounted
## The 3D intro's simulation (setup_intro, asmorig/seg003.asm): the computer driver in the Countach
## (setup_aero_trackdata(carcoun, 1)) round init_plantrak's loop of four corners at columns 0-1, rows
## 28-29 of the track in memory (game_inputmode 2), one opponent_op per tick, and the eye: riding in
## the car for 6 seconds, then standing at the loop's centre (the logo's place) looking at the car,
## and after 11 seconds rising and turning towards the centre. No scene tree.

## The logo's place (transformed_shape_op at 0x400 - eye.x, -eye.y, 0x400 - eye.z).
const LOGO := Vector3i(0x400, 0, 0x400)

var map: TrackMap
var state: RaceState
var car: CarSim
## state.playerstate as init_game_state(-3) leaves it: not set up again, so where it was; here at the
## world's origin (a fresh start), far from the loop.
var player: CarSim
## var_5D4: the ticks run.
var ticks := 0
## var_E: the logo ("logo") instead of "log2", after 11 seconds.
var second_logo := false
## var_3E, var_3C, var_3A: the eye. var_6, var_4, var_2: where it looks.
var eye := Vector3i(0x400, 0x12C, 0x400)
var target := Vector3i.ZERO


## `track_map` is the track in memory (TrackMap.create), `carcoun` the Countach's data.
func _init(track_map: TrackMap, carcoun: CarData) -> void:
	map = track_map
	state = RaceState.new(map.vm)
	state.fps = CarSim.TICKS_PER_SECOND  # init_game_state(-3): word_4499C = 100 / framespersec
	player = CarSim.new(carcoun, state)
	car = CarSim.new(carcoun, state)
	car.is_opponent = true
	car.track_map = map
	_init_plantrak()


## The cars' CarSim <-> CarWheels cycle broken when the intro goes (as Race does).
func _notification(what: int) -> void:
	if what == NOTIFICATION_PREDELETE:
		for c in [player, car]:
			if c != null and c.wheels != null:
				c.wheels.sim = null


## init_plantrak (asmorig/seg001.asm): game_inputmode 2, the start at column 1, row 0x1C, the path
## pieces of the loop in td17/td21/td22/trackdata18, the route in trackdata3, oppnentSped 0xC8, and the
## opponent at (0x17700 / 64, 0, trackpos[0x1C] + 0x12E) facing north (init_carstate_from_simd), its
## first guide point from sub_18D60.
func _init_plantrak() -> void:
	var vm := map.vm
	state.set_input_mode(2)
	vm.set_byte("startcol2", 1)
	vm.set_byte("startrow2", 0x1C)
	var elements := [7, 6, 8, 9, 7]
	var cols := [1, 0, 0, 1, 1]
	var rows := [0x1C, 0x1C, 0x1D, 0x1D, 0x1C]
	for i in 5:
		vm.set_far_byte("td17_trk_elem_ordered", i, elements[i])
		vm.set_far_byte("td21_col_from_path", i, cols[i])
		vm.set_far_byte("td22_row_from_path", i, rows[i])
		vm.set_far_byte("trackdata18", i, 0)
	var route := [0, 1, 2, 3, 4, 1, 2, 3, 4, 1, 2, 3, 4, 0, 1, 2, 3, 0]
	for i in route.size():
		vm.set_far_word("trackdata3", i * 2, route[i])
	vm.set_byte("oppnentSped", 0xC8)
	car.opponent_sped0 = 0xC8
	map.setup_error = 0  # the loop is a path to follow, whatever track_setup made of the track
	car.reset(Vector3(0x17700 >> 6, 0.0, vm.table_s16("trackpos", 0x1C) + 0x12E - CarSim.Z_OFFSET), 0.0)
	car.stand_at(0)
	player.reset(Vector3(0.0, 0.0, -CarSim.Z_OFFSET), 0.0)


## One tick of setup_intro's loop: do_opponent_op, then after 11 seconds the eye's move (up 20, south
## 5, to the centre's column by 10) and its target's (towards the centre by 1).
func step() -> void:
	car.opponent_op(player)
	ticks += 1
	if ticks > 11 * state.fps:
		second_logo = true
		eye.y += 0x14
		eye.z -= 5
		var dx := eye.x - 0x400
		if absi(dx) < 0xA:
			eye.x = 0x400
		elif dx > 0:
			eye.x -= 0xA
		elif dx < 0:
			eye.x += 0xA
		target.x += -1 if target.x > 0x400 else (1 if target.x < 0x400 else 0)
		target.z += -1 if target.z > 0x400 else (1 if target.z < 0x400 else 0)


## The car's body in world units (car_posWorld1 >> 6).
func car_position() -> Vector3i:
	return CameraRig.car_position(car)


## The picture's view as setup_intro picks it before intro_op: {"eye", "yaw", "pitch" (1/1024 turns,
## yaw counted to the left), "car" (drawn or not)}. Riding in the car for 6 seconds (its heading, 20
## units above its body); to 11 seconds the eye at (0x400, 0x5A, 0x400) and the target the car;
## after that the moving eye and target of `step`.
func view() -> Dictionary:
	var at := car_position()
	var yaw := -1
	var pitch := 0
	var show_car := true
	if ticks < 6 * state.fps:
		show_car = false
		yaw = (-car.heading_units) & 0x3FF  # car_rotate.vx
		eye = Vector3i(at.x, at.y + 0x14, at.z)
	elif ticks < 11 * state.fps:
		eye = Vector3i(0x400, 0x5A, 0x400)
		target = at
	if yaw == -1:
		yaw = (-BtoVm.polar_angle(CarSim._s16(target.x - eye.x), CarSim._s16(target.z - eye.z))) & 0x3FF
		var flat := BtoVm.polar_radius(CarSim._s16(target.x - eye.x), CarSim._s16(target.z - eye.z))
		pitch = BtoVm.polar_angle(CarSim._s16(target.y - eye.y), flat) & 0x3FF
	return {"eye": eye, "yaw": yaw, "pitch": pitch, "car": show_car}
