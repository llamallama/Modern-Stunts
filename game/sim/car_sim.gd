class_name CarSim
extends RefCounted
## Car simulation, fixed step (TICKS_PER_SECOND), no scene-tree dependencies.
##
## Engine, gearbox and speed are a port of restunts' update_car_speed
## (statecar.c). Steering and motion are a simple bicycle model standing in
## for update_player_state's wheel and surface physics, which is not ported yet.

const TICKS_PER_SECOND := 20
const INPUT_ACCELERATE := 1
const INPUT_BRAKE := 2
## The original's input bits: its key table maps Right to 4 and Left to 8.
const INPUT_STEER_RIGHT := 4
const INPUT_STEER_LEFT := 8

const TWO_PI_UNITS := 1024.0  # the original measures angles in 1/1024 turns
const WORLD_MIN := 60.0
const WORLD_MAX := 30660.0
## position.z is the original's Z minus this, so it runs from -30720 to 0.
const Z_OFFSET := 30720.0
const GRASS_DECEL_DIV := [255, 256, 192, 128, 64]
## Box corner signs, word_3BE04 and word_3BE0C.
const CORNER_X := [-1.0, 1.0, 1.0, -1.0]
const CORNER_Z := [1.0, 1.0, -1.0, -1.0]

var car: CarData
var automatic := true

# Engine state (names follow restunts' CARSTATE).
var speed := 0  # unsigned 16 bit, 256 per mph
var speed2 := 0
var last_speed := 0
var currpm := 0
var last_rpm := 0
var current_gear := 1
var changing_gear := false
var gear_ratio := 0
var gear_ratio_shr8 := 0
var knob := Vector2i.ZERO
var knob_target := Vector2i.ZERO
var gear_timer := 0
var engine_limiter_timer := 0
var pseudo_gravity := 0
var on_ground := true  # some wheel touches the ground (car_sumSurfAllWheels != 0)

# Steering and grip state (names follow restunts' CARSTATE).
var steering_angle := 0  # steering wheel, +-240; positive turns right
var front_wheel_angle := 0  # car_40MfrontWhlAngle, a quarter of it is the wheel angle in 1/1024 turns
var wheel_angle36 := 0  # car_36MwhlAngle: direction of travel relative to the body while sliding
var angle_z := 0  # body rotation relative to the wheels during a large slide
var sliding := false

## Collision data; null means open, level ground.
var track_map: TrackMap
## Per wheel surface type (TrackMap.ROAD ...), front left, front right, rear right, rear left.
var surface_whl: Array[int] = [1, 1, 1, 1]
## 0 = running, 1 = crashed into something, 2 = fell in water.
var crash_state := 0
## car_is_braking: set by update_car_speed while the brake input is held; lights the brake lights.
var is_braking := false
## Test hook: called with 0 just before and 1 just after the part of the tick that is the original's
## update_player_state (game/tools/test_physics_diff.gd), and with 2 just before the rest of
## player_op, TrackGuide.tail (game/tools/test_guide_diff.gd).
var tick_hook := Callable()
var crash_why := ""  # which check fired, for debugging
var wheels := CarWheels.new(self)
## Signs the car has knocked over (state.field_3FA).
var signs_hit: Array[bool] = []
## Pieces of knocked-over signs in flight (state_op_unk, sub_19BA0).
var debris := Debris.new()
## The camera modes and what they follow (frame.c / seg005.asm).
var camera := CameraRig.new()
## The path piece, guide point and penalty bookkeeping of player_op.
var guide := TrackGuide.new()
## state.game_frame (counted from the first step) and game_pEndFrame (the frame of the crash).
var game_frame := 0
var crash_frame := 0
## The end of the race (update_crash_state, update_gamestate): state.game_3F6autoLoadEvalFlag (the
## first crash kind, 3 for the finish), game_frame_in_sec / game_frames_per_sec (the ticks run since,
## and how many to run before the race ends), byte_449DA (the race is over: the original leaves for
## the evaluation screen there) and game_total_finish (the finish time with the penalty).
var end_kind := 0
var end_ticks := 0
var end_ticks_needed := 1
var race_over := false
var total_finish := 0
## Wheel contact point heights (world units, y up) and vertical speeds (car_rc1, 1/64 units
## per tick, positive = falling).
var wheel_y: Array[float] = [0.0, 0.0, 0.0, 0.0]
var wheel_fall: Array[int] = [0, 0, 0, 0]
## Body tilt in radians: pitch is positive nose up, roll is the original's minusRotate z
## (negative when the left side is higher).
var pitch := 0.0
var roll := 0.0
## Wheel contact positions after the last tick, original coordinates (x east, z north).
var wheel_xz: Array[Vector2] = [Vector2.ZERO, Vector2.ZERO, Vector2.ZERO, Vector2.ZERO]

# Pose in the original's left-handed axes: world units, +X east, +Y up, +Z north.
# The heading is in 1/1024 turns; 0 faces north and positive turns right.
var position := Vector3.ZERO
var heading_units := 512

## Heading in radians for rendering.
var yaw: float:
	get:
		return heading_units * TAU / TWO_PI_UNITS


## state.game_inputmode: 0 before the first input, 1 racing. Tools that drive a
## car directly keep the default 1.
var input_mode := 1
## byte_4393C: 1 while the truck's ramp lowers, 2 while the car drives itself off, 0 when done.
var intro_stage := 0
## game_replay_mode == 1: the start sequence plays (the original runs it as a replay).
var intro_active := false
## word_44DCA: the truck ramp's angle, 0 raised up to 0x1C2 lowered.
var ramp_angle := 0
## Set when the car was moved by the end of the start sequence; the view clears it.
var teleported := false
var _start_pos := Vector3.ZERO
var _start_heading := 0.0


func _init(car_data: CarData) -> void:
	car = car_data
	reset(Vector3.ZERO, 0.0)


func reset(pos: Vector3, heading: float) -> void:
	position = pos
	heading_units = roundi(heading * TWO_PI_UNITS / TAU) & 0x3FF
	steering_angle = 0
	front_wheel_angle = 0
	wheel_angle36 = 0
	angle_z = 0
	sliding = false
	crash_state = 0
	is_braking = false
	surface_whl = [1, 1, 1, 1]
	speed = 0
	speed2 = 0
	last_speed = 0
	currpm = car.idle_rpm
	last_rpm = currpm
	current_gear = 1
	changing_gear = false
	gear_ratio = car.gear_ratios[1]
	gear_ratio_shr8 = gear_ratio >> 8
	knob = car.knob_points[1]
	knob_target = knob
	gear_timer = 0
	engine_limiter_timer = 0
	pseudo_gravity = 0
	pitch = 0.0
	roll = 0.0
	wheel_fall = [0, 0, 0, 0]
	signs_hit.clear()
	debris.clear()
	game_frame = 0
	crash_frame = 0
	end_kind = 0
	end_ticks = 0
	end_ticks_needed = 1  # init_game_state
	race_over = false
	total_finish = 0
	intro_active = false
	intro_stage = 0
	ramp_angle = 0
	if track_map != null:
		signs_hit.resize(track_map.signs.size())
	guide.reset(track_map)
	camera.reset(track_map)
	_reset_wheels()


func set_input_mode(mode: int) -> void:
	input_mode = mode
	if track_map != null:
		track_map.vm.set_byte("state.game_inputmode", mode)


## init_game_state(-1) after the start sequence, or a start with no sequence:
## the car stands at the start line and the race waits for the first input.
func start_waiting(pos: Vector3, heading: float) -> void:
	_start_pos = pos
	_start_heading = heading
	set_input_mode(0)
	reset(pos, heading)
	# init_carstate_from_simd (restunts.c): the wheels are set to posY = hillHeightConsts[hillFlag]
	# without looking at the ground (our reset probes it and found 1 on the start tile), and
	# car_posWorld1.ly = posY + 512. Nothing runs while waiting, so frame.c's camera starts from these.
	if track_map != null:
		var hill := float(TrackMap.PLATEAU_HEIGHT if track_map.vm.get_byte("hillFlag") != 0 else 0)
		for i in 4:
			wheels.whl1[i].y = hill
			wheels.whl2[i].y = hill
		wheels.body.y = hill * 64.0 + 512.0
		wheels._publish()


## The start sequence (restunts.c: game_replay_mode 1, byte_4393C 1): the car
## starts 240 units further back and 0x580 (1/64 units) higher, on the truck's
## deck, and the ramp lowers.
func begin_intro(pos: Vector3, heading: float) -> void:
	start_waiting(pos, heading)
	var angle: int = track_map.vm.get_var("track_angle")
	var hill := float(TrackMap.PLATEAU_HEIGHT if track_map.vm.get_byte("hillFlag") != 0 else 0)
	var x := pos.x + BtoVm.multiply_and_scale(BtoVm.sin_fast(angle), -240)
	var z := pos.z + BtoVm.multiply_and_scale(BtoVm.cos_fast(angle), -240)
	reset(Vector3(x, 0.0, z), heading)
	# init_carstate_from_simd: wheels at the hill height, body 512 (1/64 units) above; then +0x580.
	for i in 4:
		wheels.whl1[i].y = hill
		wheels.whl2[i].y = hill
	wheels.body.y = hill * 64.0 + 512.0 + 0x580
	wheels._publish()
	# frame.c draws the car at its body position (world1), 30 units up here; the
	# view takes `position` (the wheels' average, 0 until the first tick), so
	# show the body's height minus the usual 6 units between body and wheels.
	position.y = wheels.body.y / 64.0 - 6.0
	intro_active = true
	intro_stage = 1
	ramp_angle = 0


## update_gamestate's branch for game_inputmode 0 with game_replay_mode 1, then
## the main loop's checks: the sequence ends when the car has stopped, or at
## Space or Enter (get_kb_or_joy_flags & 0x30).
func _step_intro(input: int) -> void:
	game_frame += 1
	if intro_stage != 0:
		if ramp_angle < 0x1C2:
			ramp_angle += 8
		if intro_stage == 1 and ramp_angle > 0x180:
			intro_stage = 2
		if intro_stage == 2:
			var angle: int = track_map.vm.get_var("track_angle")
			var tile := track_map.gate_tile()
			var cx := (tile.x << 10) + 0x200
			var cz := ((29 - tile.y) << 10) + 0x200
			var lx := floori(wheels.body.x) >> 6
			var lz := floori(wheels.body.z) >> 6
			var ahead := BtoVm.multiply_and_scale(BtoVm.cos_fast(angle), cz - lz) + BtoVm.multiply_and_scale(BtoVm.sin_fast(angle), cx - lx)
			if ahead <= 0xE4:
				if speed != 0:
					_player_op(INPUT_BRAKE)
				else:
					intro_stage = 0
			elif speed < 0x500:
				_player_op(INPUT_ACCELERATE)
			else:
				_player_op(0)
	if intro_stage == 0 or (input & 0x30) != 0:
		teleported = true
		start_waiting(_start_pos, _start_heading)


func _reset_wheels() -> void:
	wheels.reset(position.x, position.z + Z_OFFSET, heading_units, position.y)


## Orientation of the car body in Godot's axes: the original's
## Y(heading) X(-pitch) Z(-roll) with its Z axis negated.
func body_basis() -> Basis:
	return Basis(Vector3.UP, -yaw) * Basis(Vector3.RIGHT, pitch) * Basis(Vector3.BACK, -roll)


func mph() -> float:
	return speed2 / 256.0


## One game tick: player_op, then the debris (restunts.c runs sub_19BA0 after
## the cars while any piece is flying).
func step(input: int) -> void:
	if intro_active:
		_step_intro(input)
		return
	if input_mode == 0:
		# Nothing runs while the race waits (the main loop keeps game_frame at 0);
		# update_gamestate starts the race on the first non-zero input.
		if input == 0:
			return
		set_input_mode(1)
	game_frame += 1  # update_gamestate counts the frame before player_op
	_count_to_race_end()
	_player_op(input)
	camera.step(self)  # sub_2298C, after player_op while game_inputmode is not 0
	if debris.active:
		debris.update(int(wheels.body.y))


## update_gamestate after counting the frame: once a crash or the finish has set end_kind, the ticks
## since are counted up to end_ticks_needed; a crashed car (kind 1) still moving gets one tick more
## each time, otherwise the race is over (byte_449DA; game_replay_mode is 0 here).
func _count_to_race_end() -> void:
	if end_kind == 0 or end_ticks >= end_ticks_needed:
		return
	end_ticks += 1
	if end_ticks == end_ticks_needed and not race_over:
		if crash_state == 1 and speed2 != 0:
			end_ticks_needed += 1
		else:
			race_over = true


func _player_op(input: int) -> void:
	guide.begin_tick()
	if crash_state != 0:
		guide.crashed_tick()
		input = INPUT_BRAKE
		# player_op: a crashed car that has come to rest is no longer simulated
		if speed2 == 0 and speed == 0 and wheel_fall.max() == 0:
			return
	_update_speed(input)
	_update_steering((input >> 2) & 3)
	_update_grip()
	if tick_hook.is_valid():
		tick_hook.call(0)
	wheels.move()
	_hit_objects()
	if tick_hook.is_valid():
		tick_hook.call(1)
	on_ground = false
	for surface in surface_whl:
		if surface != 0:
			on_ground = true
	if tick_hook.is_valid():
		tick_hook.call(2)
	guide.tail(self)


## restunts upd_statef20_from_steer_input: the steering wheel moves a speed
## dependent amount per tick towards the pressed side and back to center.
func _update_steering(steer_input: int) -> void:
	var di := steering_angle
	var base := (speed2 >> 10) & 0xFC
	var response: int = SteerTable.TABLE[base + steer_input]
	var si := response
	if si > 0:
		if di < -1:
			si <<= 2
	elif si < 0:
		if di > 1:
			si <<= 2
	if si == 0 and speed2 != 0 and di != 0:
		si = SteerTable.TABLE[base + 1] << 1
		if absi(di) > si:
			if di > 0:
				si = -si
		else:
			si = -di
	si = clampi(si, -0x50, 0x50)
	di = clampi(di + si, -0xF0, 0xF0)
	if response == 0 and absi(di) < 8:
		di = 0
	steering_angle = di


## restunts update_grip (player path, road surface on every wheel): turns the
## steering wheel into a front wheel angle, limited by tire grip.
func _update_grip() -> void:
	if not on_ground:
		front_wheel_angle = 0
		sliding = false
		return
	var grass := 0
	var grip_sum := 0
	for surface in surface_whl:
		if surface == TrackMap.GRASS:
			grass += 1
		grip_sum += car.surface_grip[surface] if surface < car.surface_grip.size() else 0
	if grass > 0:
		speed2 -= speed2 / GRASS_DECEL_DIV[grass]
		speed = speed2
	var initial := steering_angle + wheel_angle36
	var wheel := initial
	var speed8 := speed >> 8
	var demanded := ((((speed8 * speed8) & 0xFFFF) >> 6) * (absi(wheel) >> 3)) & 0xFFFF
	var combined := ((car.grip * 2) * grip_sum) >> 10

	# With no steering the heading eases onto the nearest quarter turn.
	if steering_angle == 0:
		var off := heading_units & 0xFF
		if off > 0x7F:
			off -= 0x100
		if off != 0 and absi(off) < 8:
			heading_units = (heading_units - signi(off)) & 0x3FF

	var slip := 0
	if demanded > combined:
		sliding = true
		wheel = (speed8 * speed8) / (combined << 8)
		if initial < 0:
			wheel = -wheel
		wheel = (3 * wheel + initial) >> 2
		slip = initial - wheel
	else:
		sliding = false
	front_wheel_angle = wheel if angle_z == 0 and crash_state != 1 else 0

	if combined + 1000 < demanded:
		angle_z += int((wheel - initial) / 14)
		angle_z = int(angle_z / 2)
	elif angle_z != 0:
		angle_z += int((wheel - initial) / 14)
		angle_z = int(angle_z / 2)
		if angle_z == 0:
			var c := _cos_units(wheel_angle36)
			speed2 = (c * speed2) >> 14
			if c < 0:
				speed2 = 0
			wheel_angle36 = 0
	if wheel_angle36 != 0 and angle_z == 0:
		wheel_angle36 = (wheel_angle36 * 15) >> 4
	if angle_z != 0:
		wheel_angle36 -= angle_z

	if sliding:
		var loss := absi(slip) * 2
		if speed > loss:
			if speed2 > loss:
				speed -= loss
				speed2 -= loss
			else:
				speed = 0
				speed2 = 0
		else:
			speed = 0
			speed2 = 0


## The end of update_player_state: solid objects on the car's tile, the
## warning sign there, and the start gate posts.
func _hit_objects() -> void:
	var p := Vector3i((wheels.body / 64.0).floor())
	var col := p.x >> 10
	var tile_south := 29 - (p.z >> 10)
	if col < 0 or col >= TrackMap.SIZE or tile_south < 0 or tile_south >= TrackMap.SIZE:
		return
	for o in track_map.objects_near(col, tile_south):
		if _collides(p, TrackMap.OBJECT_BOX, o):
			wheel_angle36 -= 0x200
			crash(1, "object")
			wheels.undo_pose()
			return
	var index := track_map.sign_tiles[(29 - tile_south) * TrackMap.SIZE + col]
	if index != 0xFF and not signs_hit[index]:
		if _collides(p, TrackMap.SIGN_BOX, track_map.signs[index].pos):
			signs_hit[index] = true
			# state_op_unk(sign + 2, -car_rotate.x, speed2 * 0x580 / 0x3C00); our heading is -car_rotate.x
			debris.spawn(index + 2, heading_units, (speed2 * 0x580) / 0x3C00)
	if Vector2i(col, tile_south) == track_map.gate_tile():
		for post in track_map.gate_posts():
			if _collides(p, TrackMap.GATE_BOX, post):
				crash(1, "gate")
				wheels.undo_pose()
				return


## car_car_coll_detect_maybe (asmorig/seg001.asm): the car at `p` against an unrotated box at `o`, in 16 bit
## words and the 14 bit matrices (Mat14), as the asm does. Boxes are half width, height, half length,
## bounding radius. First the car's four corners against the box (the box's own rotation is zero, so its
## matrices are the identity), then the box's four corners against the car's box.
func _collides(p: Vector3i, box: Vector4, o: Vector3i) -> bool:
	var own := car.collide_box
	var reach := int(own.w) + int(box.w)
	var d := p - o
	if absi(d.x) > reach or absi(d.z) > reach or absi(d.y) > reach:
		return false
	if BtoVm.polar_radius(BtoVm.polar_radius(d.x, d.y), d.z) > reach:
		return false
	var own_x := int(own.x)
	var own_z := int(own.z)
	var box_x := int(box.x)
	var box_z := int(box.z)
	var box_y := int(box.y)
	var car_matrix := Mat14.rot_zxy(-wheels.rot_z, -wheels.rot_x, heading_units, 0)  # mat_rot_zxy(-rot.z, -rot.x, -rot.y, 0)
	for i in 4:
		var corner := Mat14.mul_vector(Vector3i(int(CORNER_X[i]) * own_x, 0, int(CORNER_Z[i]) * own_z), car_matrix) + p
		var v := o - corner
		if v.y >= 0 and box_y >= v.y and v.x >= -box_x and v.x <= box_x and -box_z <= v.z and box_z >= v.z:
			return true
	var object_corners: Array[Vector3i] = []
	for i in 4:
		object_corners.append(o + Vector3i(int(CORNER_X[i]) * box_x, 0, int(CORNER_Z[i]) * box_z))
	var to_car := Mat14.rot_zxy(wheels.rot_z, wheels.rot_x, -heading_units, 1)  # mat_rot_zxy(rot.z, rot.x, rot.y, 1)
	var own_y := int(own.y)
	for i in 4:
		var v := Mat14.mul_vector(p - object_corners[i], to_car)
		if v.y >= 0 and own_y >= v.y and v.x >= -own_x and v.x <= own_x and -own_z <= v.z and own_z >= v.z:
			return true
	return false


## The original's update_crash_state (seg001.asm) for the player: 1 hit something, 2 fell in water,
## 3 crossed the finish line, 5 a hard hit that also stops the car. Kind 4 (the time limit, from the
## main loop) is not called yet.
func crash(kind: int, why := "") -> void:
	if crash_state != 0:
		return
	crash_why = why
	crash_frame = game_frame  # state.game_pEndFrame
	crash_state = 2 if kind == 2 else (3 if kind == 3 else 1)
	if crash_state == 1:
		# update_crash_state: state_op_unk(player, car_rotate.x, 0); our heading is -car_rotate.x
		debris.spawn(0, -heading_units, 0)
	if crash_state == 3:
		# game_frame + game_penalty + elapsed_time1 (0 until the replay buffer moves on after 12000
		# frames, which is not ported); the race runs one more second (framespersec ticks)
		total_finish = game_frame + guide.penalty
		end_ticks_needed = TICKS_PER_SECOND
	else:
		end_ticks_needed = TICKS_PER_SECOND << 2  # game_impactSpeed is not kept
	if end_kind == 0:
		end_kind = crash_state  # game_3F6autoLoadEvalFlag: the kind, with 5 already turned into 1
	if kind == 2 or kind == 5:
		speed = 0
		speed2 = 0


func _units_to_rad(units: float) -> float:
	return units * TAU / TWO_PI_UNITS


## cos_fast: 14 bit fixed point cosine of an angle in 1/1024 turns.
func _cos_units(units: int) -> int:
	return roundi(cos(_units_to_rad(units)) * 16384.0)


func _update_speed(input: int) -> void:
	var knob_step := 6  # knob animation speed at 20 ticks per second
	if engine_limiter_timer != 0:
		engine_limiter_timer -= 1
	last_speed = speed2
	last_rpm = currpm

	# Gear selection.
	var shift := 0
	if not automatic and not changing_gear:
		if input & 0x10:
			shift = 1
		elif input & 0x20:
			shift = -1
	elif automatic and current_gear != 0 and not changing_gear and on_ground:
		if currpm > car.upshift_rpm:
			shift = 1
		elif currpm < car.downshift_rpm:
			shift = -1
	if shift > 0 and current_gear != car.num_gears:
		current_gear += 1
		_begin_gear_change()
	elif shift < 0 and current_gear > 1:
		current_gear -= 1
		_begin_gear_change()

	# Gear knob animation; the gear takes effect when it arrives.
	if changing_gear:
		if knob.x != knob_target.x:
			if car.knob_points[0].y != knob.y:
				knob.y = _approach(knob.y, car.knob_points[0].y, knob_step)
			else:
				knob.x = _approach(knob.x, knob_target.x, knob_step)
		else:
			if knob_target.y - knob.y == 0:
				changing_gear = false
				gear_ratio = car.gear_ratios[current_gear]
				gear_ratio_shr8 = gear_ratio >> 8
			else:
				knob.y = _approach(knob.y, knob_target.y, knob_step)
	elif gear_timer != 0:
		gear_timer -= 1

	var updated := speed
	var delta := pseudo_gravity - car.aero_table[updated >> 10]
	if currpm > car.max_rpm:
		currpm = car.max_rpm - 1
		delta -= car.braking_eff
	elif (input & 3) == INPUT_ACCELERATE:
		is_braking = false
		if changing_gear:
			engine_limiter_timer = 0
			currpm -= 0x28
		elif not on_ground:
			if currpm < car.max_rpm and updated < 0xFA00:
				delta += 0x300
		else:
			var torque: int
			if current_gear <= 1 and currpm < 0xA28:
				torque = car.idle_torque
			else:
				torque = car.torque_curve[currpm >> 7]
			if engine_limiter_timer != 0 and currpm < 0x1388:
				torque = (car.idle_torque + torque) >> 1
			delta += (gear_ratio_shr8 * torque) >> 4
			delta = ((delta * 0x19) / car.mass) >> 1
			if delta > 0x128:
				engine_limiter_timer = 5
	elif (input & 3) == INPUT_BRAKE:
		engine_limiter_timer = 0
		is_braking = true
		delta -= car.braking_eff
	else:
		is_braking = false

	# Apply the speed change with 16 bit unsigned semantics.
	if delta < 0:
		if -delta > updated:
			updated = 0
		else:
			updated += delta
	elif updated < 0x8000:
		updated = (updated + delta) & 0xFFFF
	else:
		updated = (updated + delta) & 0xFFFF
		if updated < 0x8000 or updated > 0xF500:
			updated = 0xF500

	if on_ground:
		var diff := absi(speed2 - updated)
		if diff > 0x1400:
			speed = (speed + speed2) >> 1
			speed2 = speed
			engine_limiter_timer = 5
		else:
			speed = updated
			speed2 = updated
	else:
		speed = updated

	# RPM follows speed unless shifting; never below idle.
	if not changing_gear:
		currpm = (speed * gear_ratio) >> 16
	currpm = maxi(currpm, car.idle_rpm)
	if on_ground and last_rpm > currpm:
		if last_rpm - currpm > 0x7D0:
			if car.idle_torque * gear_ratio_shr8 > 0x2EE0:
				engine_limiter_timer = 0x1E
		elif currpm - last_rpm > 0x7D0:
			engine_limiter_timer = 0xA
			speed2 -= 0x500


func _begin_gear_change() -> void:
	changing_gear = true
	gear_timer = (TICKS_PER_SECOND >> 1) + TICKS_PER_SECOND
	knob_target = car.knob_points[current_gear]


func _approach(value: int, target: int, step: int) -> int:
	if absi(target - value) <= step:
		return target
	return value + step if target > value else value - step
