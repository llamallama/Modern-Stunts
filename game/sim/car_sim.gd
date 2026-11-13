class_name CarSim
extends RefCounted
## One car of a race (the original's CARSTATE with its SIMD), fixed step (TICKS_PER_SECOND), no
## scene-tree dependencies: engine, steering, grip (update_car_speed, upd_statef20_from_steer_input,
## update_grip), the wheels and collisions of update_player_state (CarWheels), its path guide
## (TrackGuide) and its crash and finish. What the cars share is in `state` (RaceState); Race steps
## the cars in update_gamestate's order.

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
## The race's shared state (the same object for every car of a race).
var state: RaceState
## update_crash_state's / update_player_state's MplayerFlag: 0 the player, 1 the opponent.
var is_opponent := false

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
## car_is_accelerating, car_speeddiff (speed2 now minus the tick before), car_demandedGrip,
## car_surfacegrip_sum (update_grip), field_42 (the slide's cut of the wheel angle, within
## update_grip) and field_CF (bit 0 the opponent is being steered this tick, 2 and 4 tyre marks).
var is_accelerating := false
var speed_diff := 0
var demanded_grip := 0
var grip_sum := 0
var slip := 0
var skid := 0
## oppnentSped[0] of the opponent's driver (update_car_speed).
var opponent_sped0 := 0
## Test hook: called with 0 just before and 1 just after the part of the tick that is the original's
## update_player_state (game/tools/test_physics_diff.gd), and with 2 just before the rest of
## player_op, TrackGuide.tail (game/tools/test_guide_diff.gd).
var tick_hook := Callable()
var crash_why := ""  # which check fired, for debugging
var wheels := CarWheels.new(self)
## The path piece, guide point and penalty bookkeeping of player_op.
var guide := TrackGuide.new()
## state.game_pEndFrame / game_oEndFrame: the frame of the crash or finish.
var crash_frame := 0
## The finish time: game_total_finish for the player (with the penalty), field_144 for the opponent.
var finish_frame := 0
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




## A car on its own gets its own RaceState (pictures, tools); Race gives every car the same one.
func _init(car_data: CarData, race_state: RaceState = null) -> void:
	car = car_data
	state = race_state if race_state != null else RaceState.new()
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
	crash_frame = 0
	finish_frame = 0
	guide.reset(track_map)
	_reset_wheels()


## init_carstate_from_simd (restunts.c): the wheels at posY = hillHeightConsts[hillFlag] without
## looking at the ground (reset probes it and finds 1 on the start tile), car_posWorld1.ly = posY + 512,
## plus `lift` (1/64 units; the start sequence puts the car 0x580 up on the truck's deck).
func stand_at_start(lift := 0) -> void:
	if track_map == null:
		return
	var hill := float(TrackMap.PLATEAU_HEIGHT if track_map.vm.get_byte("hillFlag") != 0 else 0)
	for i in 4:
		wheels.whl1[i].y = hill
		wheels.whl2[i].y = hill
	wheels.body.y = hill * 64.0 + 512.0 + lift
	wheels._publish()


func _reset_wheels() -> void:
	wheels.reset(position.x, position.z + Z_OFFSET, heading_units, position.y)


## Orientation of the car body in Godot's axes: the original's
## Y(heading) X(-pitch) Z(-roll) with its Z axis negated.
func body_basis() -> Basis:
	return Basis(Vector3.UP, -yaw) * Basis(Vector3.RIGHT, pitch) * Basis(Vector3.BACK, -roll)


func mph() -> float:
	return speed2 / 256.0


## player_op (seg001.asm) from the input bits, with `other` the other car of the race (null: none).
func player_op(input: int, other: CarSim = null) -> void:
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


## update_grip (seg001.asm): grass slows the car; the grip the turn asks for (car_demandedGrip) against
## what the tyres give (car_surfacegrip_sum). For the player (the routine's flag 1) the steering wheel
## becomes the front wheel angle, cut back while sliding, and the slide turns the body (car_angle_z);
## the opponent's front wheels follow its steering angle directly.
func _update_grip() -> void:
	if not on_ground:  # car_sumSurfAllWheels
		front_wheel_angle = 0
		sliding = false
		return
	var grass := 0
	for surface in surface_whl:
		if surface == TrackMap.GRASS:
			grass += 1
	if grass > 0:
		speed2 = (speed2 - speed2 / GRASS_DECEL_DIV[grass]) & 0xFFFF
		speed = speed2
	var initial := _s16(steering_angle + wheel_angle36)
	var wheel := initial  # var_C
	var speed8 := speed >> 8
	var turn := _s16(absi(wheel)) >> 3
	var demanded := ((((speed8 * speed8) & 0xFFFF) >> 6) * (turn & 0xFFFF)) & 0xFFFF
	var grip_words := 0
	for surface in surface_whl:
		grip_words += car.surface_grip[surface] if surface < car.surface_grip.size() else 0
	var combined := _s16((_s16(car.grip * 2) * _s16(grip_words)) >> 10)
	demanded_grip = _s16(demanded)
	grip_sum = combined
	if not is_opponent:
		# with the wheel straight the heading eases onto the nearest quarter turn
		# (the low byte of car_rotate.x, which is minus our heading)
		if steering_angle == 0:
			var off := heading_units & 0xFF
			if off > 0x7F:
				off -= 0x100
			if off != 0 and absi(off) < 8:
				heading_units = (heading_units - signi(off)) & 0x3FF
		if _s16(demanded) > combined:
			sliding = true
			var den := combined << 8
			wheel = _s16(int((speed8 * speed8) / den) if den != 0 else 0)
			if initial < 0:
				wheel = _s16(-wheel)
			wheel = _s16(_s16(wheel * 3) + initial) >> 2
			slip = _s16(initial - wheel)  # field_42
		else:
			sliding = false
		front_wheel_angle = wheel if angle_z == 0 and crash_state != 1 else 0
		if absi(wheels.rot_z) > 4:
			# on a banked corner (elements 0x34-0x37) the bank adds to the wheel angle
			var col := (floori(wheels.body.x) >> 16) & 0xFF
			var row := (floori(wheels.body.z) >> 16) & 0xFF
			var el := track_map.vm.far_byte("td14_elem_map_main", row * 30 + col)
			if el == 0xFD:
				col = (col - 1) & 0xFF
				row = (row + 1) & 0xFF
			elif el == 0xFE:
				row = (row + 1) & 0xFF
			elif el == 0xFF:
				col = (col - 1) & 0xFF
			el = track_map.vm.far_byte("td14_elem_map_main", row * 30 + col)
			if el >= 0x34 and el <= 0x37:
				front_wheel_angle = _s16(front_wheel_angle + int(wheels.rot_z / 5))
		if combined + 0x3E8 < _s16(demanded):
			angle_z = _s16(angle_z + int(_s16(wheel - initial) / 14))
			angle_z = int(angle_z / 2)
		elif angle_z != 0:
			angle_z = _s16(angle_z + int(_s16(wheel - initial) / 14))
			angle_z = int(angle_z / 2)
			if angle_z == 0:
				var c := BtoVm.cos_fast(wheel_angle36)
				speed2 = BtoVm.multiply_and_scale(c, _s16(speed2)) & 0xFFFF
				if c < 0:
					speed2 = 0
				wheel_angle36 = 0
	else:
		front_wheel_angle = _s16(steering_angle << 2)
		if angle_z != 0:
			angle_z = _s16(angle_z * 15) >> 4
	if wheel_angle36 != 0 and angle_z == 0:
		wheel_angle36 = _s16(wheel_angle36 * 15) >> 4
	if angle_z != 0:
		wheel_angle36 = _s16(wheel_angle36 - angle_z)
	if sliding:
		var loss := (_s16(absi(slip)) << 1) & 0xFFFF
		if speed > loss:
			if speed2 > loss:
				speed -= loss
				speed2 -= loss
			else:
				speed = 0
				speed2 = 0
			if crash_state == 0:
				skid |= 2 if surface_whl.has(TrackMap.ROAD) else 4  # field_CF: tyre marks / sound
		else:
			speed = 0
			speed2 = 0
	slip = 0


## A signed 16 bit word, as the original's arithmetic keeps it.
static func _s16(v: int) -> int:
	v &= 0xFFFF
	return v - 0x10000 if v >= 0x8000 else v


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
	if index != 0xFF and not state.signs_hit[index]:
		if _collides(p, TrackMap.SIGN_BOX, track_map.signs[index].pos):
			state.signs_hit[index] = true
			# state_op_unk(sign + 2, -car_rotate.x, speed2 * 0x580 / 0x3C00); our heading is -car_rotate.x
			state.debris.spawn(index + 2, heading_units, (speed2 * 0x580) / 0x3C00)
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


## The original's update_crash_state (seg001.asm) for this car (MplayerFlag = is_opponent): 1 hit
## something, 2 fell in water, 3 crossed the finish line, 4 the time limit (not called yet), 5 a hard
## hit that also stops the car. Only the player's call counts towards the end of the race.
func crash(kind: int, why := "") -> void:
	if crash_state != 0:
		return
	crash_why = why
	var stop := false
	match kind:
		1, 5:
			stop = kind == 5
			kind = 1
			crash_state = 1
			# state_op_unk(MplayerFlag, car_rotate.x, 0); our heading is -car_rotate.x
			state.debris.spawn(1 if is_opponent else 0, -heading_units, 0)
			if not is_opponent:
				state.end_ticks_needed = TICKS_PER_SECOND << 2  # game_impactSpeed is not kept
		2:
			stop = true
			crash_state = 2
			if not is_opponent:
				state.end_ticks_needed = TICKS_PER_SECOND << 2
		3:
			crash_state = 3
			# game_frame (+ game_penalty for the player) + elapsed_time1 (0 until the replay buffer moves on
			# after 12000 frames, which is not ported); the race runs one more second (framespersec ticks)
			if is_opponent:
				finish_frame = state.game_frame  # state.field_144
			else:
				finish_frame = state.game_frame + guide.penalty  # state.game_total_finish
				state.end_ticks_needed = TICKS_PER_SECOND
		4:
			pass  # the time limit sets game_frame_in_sec = game_frames_per_sec = 1; not ported yet
	if stop:
		speed = 0
		speed2 = 0
	crash_frame = state.game_frame  # game_pEndFrame / game_oEndFrame
	if state.end_kind == 0 and not is_opponent:
		state.end_kind = kind  # game_3F6autoLoadEvalFlag


## update_car_speed (seg001.asm): gearbox (the automatic shifts only with a rear wheel on the ground),
## the gear knob's movement, and the speed from gravity, air resistance, the engine's pull (accelerate,
## input bit 1) or the brakes (bit 2), in the original's unsigned 16 bit words. The opponent (the
## routine's flag 1) brakes twice as hard and loses pull by its driver's first `sped` value.
func _update_speed(input: int) -> void:
	var knob_step := 6 if TICKS_PER_SECOND == 20 else 12
	if engine_limiter_timer != 0:
		engine_limiter_timer -= 1
	speed_diff = _s16(speed2 - last_speed)
	last_speed = speed2
	last_rpm = currpm
	var rear := surface_whl[2] + surface_whl[3]  # car_sumSurfRearWheels

	# Gear selection.
	var shift := 0
	if not automatic and not changing_gear:
		if input & 0x10:
			shift = 1
		elif input & 0x20:
			shift = -1
	elif current_gear != 0 and not changing_gear and rear != 0:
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
		if knob.x == knob_target.x:
			if knob_target.y == knob.y:
				changing_gear = false
				gear_ratio = car.gear_ratios[current_gear]
				gear_ratio_shr8 = gear_ratio >> 8
			else:
				knob.y = _approach(knob.y, knob_target.y, knob_step)
		elif car.knob_points[0].y == knob.y:
			knob.x = _approach(knob.x, knob_target.x, knob_step)
		else:
			knob.y = _approach(knob.y, car.knob_points[0].y, knob_step)
	elif gear_timer != 0:
		gear_timer -= 1

	var updated := speed
	var delta := _s16(pseudo_gravity - car.aero_table[updated >> 10])
	if currpm > car.max_rpm:
		currpm = car.max_rpm - 1
		delta = _s16(delta - car.braking_eff)
	elif (input & 3) == INPUT_ACCELERATE:
		is_braking = false
		is_accelerating = true
		if changing_gear:
			engine_limiter_timer = 0
			currpm = (currpm - (0x28 if TICKS_PER_SECOND != 10 else 0x50)) & 0xFFFF
		elif rear == 0:
			if currpm < car.max_rpm and updated < 0xFA00:
				delta = _s16(delta + 0x300)
		else:
			var torque: int
			if current_gear <= 1 and currpm < 0xA28:
				torque = car.idle_torque
			else:
				torque = car.torque_curve[currpm >> 7]
			if engine_limiter_timer != 0 and currpm < 0x1388:
				torque = (car.idle_torque + torque) >> 1
			delta = _s16(delta + (((gear_ratio_shr8 * torque) & 0xFFFF) >> 4))
			# __aFlmul(delta, 0x19), __aFuldiv by the mass: an unsigned division of the 32 bit product
			delta = _s16(((delta * 0x19) & 0xFFFFFFFF) / car.mass) >> 1
			if is_opponent:
				var weaker := (((0xC8 - opponent_sped0) & 0xFFFF) >> 1) & 0xFF
				if weaker != 0:
					delta = _s16(delta - int((weaker * delta) / 0xC8))
			if delta > 0x128:
				engine_limiter_timer = 5
	elif (input & 3) == INPUT_BRAKE:
		is_accelerating = false
		engine_limiter_timer = 0
		is_braking = true
		delta = _s16(delta - (_s16(car.braking_eff << 1) if is_opponent else car.braking_eff))
	else:
		is_accelerating = false
		is_braking = false
	if TICKS_PER_SECOND == 10:
		delta = _s16(delta * 2)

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

	if rear != 0:
		var diff := _s16(speed2 - updated)
		if diff < 0:
			diff = _s16(-diff)
		if diff > 0x1400:
			speed = (speed + speed2) >> 1
			speed2 = speed
			engine_limiter_timer = 5
		else:
			speed = updated
			speed2 = updated
	else:
		speed = updated

	# update_rpm_from_speed: the engine follows the speed unless shifting; never below idle
	if not changing_gear:
		currpm = (speed * gear_ratio) >> 16
	if currpm < car.idle_rpm:
		currpm = car.idle_rpm
	if on_ground and last_rpm > currpm:
		if last_rpm - currpm > 0x7D0:
			if _s16(car.idle_torque * gear_ratio_shr8) > 0x2EE0:
				engine_limiter_timer = 0x1E
		elif currpm - last_rpm > 0x7D0:
			engine_limiter_timer = 0xA
			speed2 = (speed2 - 0x500) & 0xFFFF


func _begin_gear_change() -> void:
	changing_gear = true
	gear_timer = (TICKS_PER_SECOND >> 1) + TICKS_PER_SECOND
	knob_target = car.knob_points[current_gear]


func _approach(value: int, target: int, step: int) -> int:
	if absi(target - value) <= step:
		return target
	return value + step if target > value else value - step
