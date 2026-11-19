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
## A second player drives the opponent's car (a plugin's SimRegistry.drive_opponent; never in the
## original): player_op with the player's rules (its guide, penalties, finish check, grip and
## brakes), its times kept as the opponent's (field_144, game_oEndFrame) plus its own penalty.
var human := false
## Both cars of a race with a second player (SimPlugins.attach_to; never in the original): the slide
## angle a bump leaves (wheel_angle36) eases to 0 from either side. The original's sar keeps one of
## -1 to -15 for good, and the car then turns with the wheel straight; a computer opponent seldom
## bumps the player, two players often.
var two_players := false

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
## field_C8: the car touched the other one and has not moved freely since.
var touching := false
## car_is_accelerating, car_speeddiff (speed2 now minus the tick before), car_demandedGrip,
## car_surfacegrip_sum (update_grip), field_42 (the slide's cut of the wheel angle, within
## update_grip) and field_CF (sound: bit 0 the engine runs, set each tick by player_op and
## opponent_op, 2 and 4 tyre marks, 0x10 a wall, 0x20 a hard landing).
var is_accelerating := false
var speed_diff := 0
var demanded_grip := 0
var grip_sum := 0
var slip := 0
var skid := 0
## oppnentSped[0] of the opponent's driver (update_car_speed).
var opponent_sped0 := 0
## Test hook: called with -1 just before player_op's update_car_speed (the input in `tick_input`;
## game/tools/test_opponent_diff.gd's RPL mode), 0 just before and 1 just after the part of the tick
## that is the original's update_player_state (game/tools/test_physics_diff.gd), and with 2 just before
## the rest of player_op, TrackGuide.tail (game/tools/test_guide_diff.gd).
var tick_hook := Callable()
var tick_input := 0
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
## The race's plugin side (SimPlugins; null without plugins: the routines run directly). Wired
## routines go through its Callables (SimRegistry.ROUTINES).
var plugins: SimPlugins
## Plugins' own values for this car: plugin id -> its Dictionary (data_of), its attachments
## (SimPlugins.attach) and the damage contacts added (SimPlugins); plain values, kept by the state
## copies, cleared by reset. The original never reads them.
var plugin_data := {}
var attachments: Array = []
var damage := 0
## A plugin's scale of the grip the tyres give (update_grip's car_surfacegrip_sum), 256 = 1x: the
## original's path (no other arithmetic) unless a plugin sets it (set_grip); with grip_ticks > 0
## it goes back to grip_back once that many racing ticks have ended (SimPlugins.tick_end). Kept by the
## state copies, back to 1x at reset.
var grip_scale := 256
var grip_ticks := 0
var grip_back := 256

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
	touching = false
	if not plugin_data.is_empty():
		plugin_data.clear()
	if not attachments.is_empty():
		attachments.clear()
	damage = 0
	grip_scale = 256
	grip_ticks = 0
	grip_back = 256
	is_accelerating = false
	speed_diff = 0
	demanded_grip = 0
	grip_sum = 0x3E8
	slip = 0
	skid = 1
	if is_opponent and not human:
		guide.reset_opponent(track_map)
	else:
		guide.reset(track_map)
	_reset_wheels()


## init_carstate_from_simd (restunts.c): the wheels at posY = hillHeightConsts[hillFlag] without
## looking at the ground (reset probes it and finds 1 on the start tile), car_posWorld1.ly = posY + 512,
## plus `lift` (1/64 units; the start sequence puts the car 0x580 up on the truck's deck).
func stand_at_start(lift := 0) -> void:
	if track_map == null:
		return
	stand_at(TrackMap.PLATEAU_HEIGHT if track_map.vm.get_byte("hillFlag") != 0 else 0, lift)


## init_carstate_from_simd's height: the wheels at `height` (world units), car_posWorld1.ly 512 above
## (1/64 units) plus `lift`.
func stand_at(height: int, lift := 0) -> void:
	var hill := float(height)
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


## The grip the tyres give scaled by `scale` / 256 (0 none, 256 the original's, 512 twice): for
## `ticks` racing ticks then back to the scale before (a skid on oil), or with ticks 0 lasting: from
## now on, or, while a timed one runs, once it has passed (what it goes back to). For plugins
## (SimPlugins counts the ticks); the opponent slides under it too (update_grip).
func set_grip(scale: int, ticks := 0) -> void:
	scale = maxi(0, scale)
	if ticks > 0:
		if grip_ticks == 0:
			grip_back = grip_scale
		grip_ticks = ticks
		grip_scale = scale
	else:
		grip_back = scale
		if grip_ticks == 0:  # a timed one running keeps its scale until it passes
			grip_scale = scale


## Plugin `id`'s Dictionary of values for this car (plugin_data), made when first asked for.
func data_of(id: String) -> Dictionary:
	if not plugin_data.has(id):
		plugin_data[id] = {}
	return plugin_data[id]


## player_op (seg001.asm) from the input bits, with `other` the other car of the race (null: none).
## `caller_si`: the SI update_gamestate holds when it calls player_op (80; a state copy's index on the tick
## it keeps one; the distance to the start line in the start sequence), which update_grip leaves on the stack.
func player_op(input: int, other: CarSim = null, caller_si := 80) -> void:
	guide.begin_tick()
	skid = 1  # field_CF: the engine runs, no tyre marks yet this tick
	if crash_state != 0:
		guide.crashed_tick()
		input = INPUT_BRAKE
		if speed2 == 0:
			skid = 0
		# player_op: a crashed car that has come to rest is no longer simulated
		if speed2 == 0 and speed == 0 and wheel_fall.max() == 0:
			return
	tick_input = input
	if tick_hook.is_valid():
		tick_hook.call(-1)
	if plugins == null:
		_update_speed(input)
	else:
		plugins.update_car_speed.call(self, input)
	if state != null:  # update_car_speed's words left where update_player_state's contact distances go
		state.residue_grip[0] = _s16(last_rpm)
		state.residue_grip[1] = _s16(speed)
		state.residue_grip[2] = _s16(gear_ratio)
	if plugins == null:
		_update_steering((input >> 2) & 3)
	else:
		plugins.upd_statef20_from_steer_input.call(self, (input >> 2) & 3)
	var speed_before_grip := speed
	var speed2_before_grip := speed2
	if plugins == null:
		_update_grip()
	else:
		plugins.update_grip.call(self)
	if state != null:
		_grip_residue(speed_before_grip, speed2_before_grip, caller_si)
	if tick_hook.is_valid():
		tick_hook.call(0)
	_update_player_state(other)
	if tick_hook.is_valid():
		tick_hook.call(2)
	if state != null and not is_opponent:
		state.trav_dist += speed2  # update_gamestate: game_travDist
	elif state != null and two_players:
		state.o_trav_dist += speed2
	guide.tail(self)


## The words update_grip leaves in that window: the caller's SI, then the operands of its first long
## multiply, and when sliding those of its long division (Chocolate's update_legacy_grip_stack_words).
func _grip_residue(speed_before: int, speed2_before: int, caller_si: int) -> void:
	var r := state.residue_grip
	r[3] = _s16(caller_si)
	if not on_ground:
		return
	var combined := _s16(car.grip << 1)
	var sliding_sum := _s16(_surface_grip())
	r[0] = -1 if sliding_sum < 0 else 0
	r[1] = combined
	r[2] = -1 if combined < 0 else 0
	if demanded_grip <= grip_sum:
		return
	var grass := _grass_wheels()
	var grip_speed := speed_before
	if grass > 0:
		speed2_before = _grass_slowed(speed2_before, grass)
		grip_speed = speed2_before
	var shr8 := (grip_speed & 0xFFFF) >> 8
	var square := (shr8 * shr8) & 0xFFFFFFFF
	var scaled := (grip_sum * 256) & 0xFFFFFFFF
	r[0] = _s16(scaled >> 16)
	r[1] = _s16(square)
	r[2] = _s16(square >> 16)


## update_player_state: the wheels and the collisions with the other car and the track's objects.
func _update_player_state(other: CarSim) -> void:
	wheels.move(other)
	if state.input_mode == 2:
		# the intro's drive jumps from loc_1620A to loc_16840: no objects, other car, sounds, top
		# points or car_sumSurfAllWheels (init_carstate_from_simd's 4 stays)
		if tick_hook.is_valid():
			tick_hook.call(1)
		return
	if plugins == null:
		_hit_objects(other)
	else:
		plugins.hit_objects.call(self, other)
	if skid & 0x30 != 0:  # a wall or a hard landing: audio_unk3 (bump, scrape)
		state.sound_events.append([RaceState.SOUND_HIT, 1 if is_opponent else 0, skid])
	if tick_hook.is_valid():
		tick_hook.call(1)
	# loc_16428: the player's jumps (all four wheels off the ground after some touched it)
	var was_on_ground := on_ground
	on_ground = false
	for surface in surface_whl:
		if surface != 0:
			on_ground = true
	if not is_opponent and not on_ground and was_on_ground and state != null:
		state.jump_count += 1
	elif is_opponent and two_players and not on_ground and was_on_ground and state != null:
		state.o_jump_count += 1


## opponent_op (seg001.asm): the computer driver. It steers at its guide point (car_vec_unk3, moved
## on along its route when it is near or far off to the side), or between that point and one beside
## it (car_vec_unk4 / 5) when the player is close ahead, which also sets "Opponent Near"
## (state.field_45E); it accelerates up to the route piece's target speed and brakes above it, when
## sliding or when its grip is short; then the car moves as the player's does (update_car_speed,
## update_grip, update_player_state) and it finishes when it is past the start line after a lap.
func opponent_op(player: CarSim) -> void:
	var max_turn := 8 if state.fps == 20 else 0x10  # var_14
	var slow_step := 1 if state.fps == 20 else 2  # var_10
	var retried := wheel_angle36 != 0 or state.input_mode == 2  # var_20
	var me := _pos64()
	var pl := player._pos64()
	skid = 0
	state.opponent_near = 0
	var to_car := Mat14.rot_zxy(wheels.rot_z, wheels.rot_x, -heading_units, 1)
	skid = 1
	if crash_state != 0:
		if speed2 == 0:
			skid = 0
	else:
		var target := guide.point
		var dist: int
		if target.y != -1:
			dist = BtoVm.polar_radius(BtoVm.polar_radius(_s16(target.x - me.x), _s16(target.y - me.y)), _s16(target.z - me.z))
		else:
			dist = BtoVm.polar_radius(_s16(target.x - me.x), _s16(target.z - me.z))
		var advance := dist < 0xC8
		while true:
			if advance:  # loc_14866
				guide.opponent_advance()
			advance = false
			var aim := _opponent_aim(player, me, pl, to_car)
			var v := Vector3i(_s16(aim.x - me.x), 0 if aim.y == -1 else _s16(aim.y - me.y), _s16(aim.z - me.z))
			var r := Mat14.mul_vector(v, to_car)
			var angle := BtoVm.polar_angle(r.x, r.z)  # var_2C
			if not sliding and absi(angle) > 0x100:
				guide.opponent_advance()
			if angle > 0x41:
				if not retried:
					retried = true
					advance = true
					continue
				angle = 0x41
			elif angle < -0x41:
				if not retried:
					retried = true
					advance = true
					continue
				angle = -0x41
			if surface_whl[0] + surface_whl[1] == 0:  # car_sumSurfFrontWheels
				angle = 0
			var d := angle - steering_angle
			if absi(d) > max_turn:
				steering_angle += -max_turn if angle < steering_angle else max_turn
			else:
				steering_angle = angle
			break
	# loc_14B72: the pedals
	var input := 0
	if surface_whl[2] + surface_whl[3] != 0:
		if crash_state != 0:
			input = INPUT_BRAKE
		elif wheel_angle36 != 0:
			var cut := slow_step << 9
			if cut > speed2:
				speed2 = 0
				wheel_angle36 = 0
			else:
				speed2 -= cut
		elif demanded_grip > grip_sum:
			input = INPUT_BRAKE
		else:
			var want := 0x4000 if state.input_mode == 2 else guide.target_speed << 8
			if ((want - 0x100) & 0xFFFF) > speed:
				input = INPUT_ACCELERATE
			elif ((want + 0x300) & 0xFFFF) < speed:
				input = INPUT_BRAKE
	if plugins == null:
		_update_speed(input)
	else:
		plugins.update_car_speed.call(self, input)
	if plugins == null:
		_update_grip()
	else:
		plugins.update_grip.call(self)
	if tick_hook.is_valid():
		tick_hook.call(0)
	_update_player_state(player)
	if crash_state == 0:
		var now := _pos64()
		var v := Vector3i(_s16(guide.point.x - now.x), _s16(guide.point.y - now.y), _s16(guide.point.z - now.z))
		var r := Mat14.mul_vector(v, Mat14.rot_zxy(wheels.rot_z, wheels.rot_x, -heading_units, 1))
		guide.direction = BtoVm.polar_angle(-r.x, r.z) & 0x3FF  # field_48
	if plugins == null:
		_finish_check()
	else:
		plugins.finish_check.call(self)


## opponent_op from loc_148B3 to loc_148C7: what the opponent steers at. Its guide point, unless the
## player is close (within 0x5A up, 0xB4 to the side, 0x258 ahead and 0xB4 behind, in the opponent's
## axes): then halfway to the point beside it on the side away from the player, and "Opponent Near"
## (1 or 2 by that side) while the player is no more than 0x4E behind and not crashed.
func _opponent_aim(player: CarSim, me: Vector3i, pl: Vector3i, to_car: PackedInt32Array) -> Vector3i:
	var target := guide.point
	if state.input_mode == 2:
		return target
	var rel := Mat14.mul_vector(Vector3i(_s16(pl.x - me.x), _s16(pl.y - me.y), _s16(pl.z - me.z)), to_car)
	if rel.y > 0x5A or absi(rel.x) > 0xB4 or rel.z > 0x258 or rel.z < -0xB4:
		return target
	var d := Vector3i(_s16(pl.x - target.x), 0 if target.y == -1 else _s16(pl.y - target.y), _s16(pl.z - target.z))
	var side := Mat14.mul_vector(d, to_car)
	var beside := guide.right if side.x < 0 else guide.left
	var aim := Vector3i(_half(beside.x + target.x), -1 if target.y == -1 else _half(beside.y + target.y), _half(beside.z + target.z))
	if rel.z > -0x4E and player.crash_state == 0:
		state.opponent_near = 2 if side.x < 0 else 1
	return aim


## (a + b) >> 1 on the sign-extended sum, as a word.
static func _half(sum: int) -> int:
	return _s16(sum >> 1)


## car_posWorld1 >> 6: the body's position in whole world units, as the original's words.
func _pos64() -> Vector3i:
	return Vector3i(_s16(floori(wheels.body.x) >> 6), _s16(floori(wheels.body.y) >> 6), _s16(floori(wheels.body.z) >> 6))


## restunts upd_statef20_from_steer_input: the steering wheel moves a speed
## dependent amount per tick towards the pressed side and back to center.
func _update_steering(steer_input: int) -> void:
	var di := steering_angle
	var base := (speed2 >> 10) & 0xFC
	var table: Array[int] = SteerTable.TABLE_10 if state.fps == 10 else SteerTable.TABLE  # steerWhlRespTable_ptr
	var response: int = table[base + steer_input]
	var si := response
	if si > 0:
		if di < -1:
			si <<= 2
	elif si < 0:
		if di > 1:
			si <<= 2
	if si == 0 and speed2 != 0 and di != 0:
		si = table[base + 1] << 1
		if absi(di) > si:
			if di > 0:
				si = -si
		else:
			si = -di
	si = clampi(si, -0xA0, 0xA0) if state.fps == 10 else clampi(si, -0x50, 0x50)
	di = clampi(di + si, -0xF0, 0xF0)
	if response == 0 and absi(di) < 8:
		di = 0
	steering_angle = di


## update_grip (seg001.asm): grass slows the car; the grip the turn asks for (car_demandedGrip) against
## what the tyres give (car_surfacegrip_sum). For the player (the routine's flag 1) the steering wheel
## becomes the front wheel angle, cut back while sliding, and the slide turns the body (car_angle_z);
## the opponent's front wheels follow its steering angle directly (and it slides only under a
## plugin's grip scale, set_grip: not the original's, never in a vanilla race).
func _update_grip() -> void:
	if not on_ground:  # car_sumSurfAllWheels
		front_wheel_angle = 0
		sliding = false
		return
	var grass := _grass_wheels()
	if grass > 0:
		speed2 = _grass_slowed(speed2, grass)
		speed = speed2
	var initial := _s16(steering_angle + wheel_angle36)
	var wheel := initial  # var_C
	var speed8 := speed >> 8
	var turn := _s16(absi(wheel)) >> 3
	var demanded := ((((speed8 * speed8) & 0xFFFF) >> 6) * (turn & 0xFFFF)) & 0xFFFF
	var combined := _s16((_s16(car.grip * 2) * _s16(_surface_grip())) >> 10)
	if grip_scale != 256:  # a plugin's (set_grip); never in a vanilla race
		combined = _s16((combined * grip_scale) >> 8)
	demanded_grip = _s16(demanded)
	grip_sum = combined
	if not is_opponent or human:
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
			wheel = _slide_wheel(initial, combined, speed8)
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
		if grip_scale != 256 or sliding:
			# not the original's: under a plugin's grip (set_grip) the opponent slides as the player
			# does (the slip's speed loss and skid bits); its sliding is never set in a vanilla race,
			# so this branch never runs there, and it goes back to false with the 1x grip
			sliding = grip_scale != 256 and _s16(demanded) > combined
			if sliding:
				slip = _s16(initial - _slide_wheel(initial, combined, speed8))
		front_wheel_angle = _s16(steering_angle << 2)
		if angle_z != 0:
			angle_z = _s16(angle_z * 15) >> 4
	if wheel_angle36 != 0 and angle_z == 0:
		if two_players and wheel_angle36 < 0:
			wheel_angle36 = -(_s16(-wheel_angle36 * 15) >> 4)  # towards 0, as a positive one goes
		else:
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


## update_grip's wheel angle while sliding: what the given grip allows at this speed, a quarter of
## the way back to the turn asked for.
static func _slide_wheel(initial: int, combined: int, speed8: int) -> int:
	# __aFldiv with the product pushed first, so it is the divisor: (combined << 8) / speed8^2
	var square := speed8 * speed8
	var wheel := _s16(int((combined << 8) / square) if square != 0 else 0)
	if initial < 0:
		wheel = _s16(-wheel)
	return _s16(_s16(wheel * 3) + initial) >> 2


## update_grip's count of the wheels on grass.
func _grass_wheels() -> int:
	var grass := 0
	for surface in surface_whl:
		if surface == TrackMap.GRASS:
			grass += 1
	return grass


## update_grip's grass slowdown of `v` with `grass` wheels on grass (grassDecelDivTab).
static func _grass_slowed(v: int, grass: int) -> int:
	return (v - v / GRASS_DECEL_DIV[grass]) & 0xFFFF


## The sum of SIMD.sliding over the four wheels' surfaces (car_surfacegrip_sum's operand).
func _surface_grip() -> int:
	var total := 0
	for surface in surface_whl:
		total += car.surface_grip[surface] if surface < car.surface_grip.size() else 0
	return total


## A signed 16 bit word, as the original's arithmetic keeps it (CarWheels, Debris and IntroDrive use it
## too).
static func _s16(v: int) -> int:
	v &= 0xFFFF
	return v - 0x10000 if v >= 0x8000 else v


## The end of update_player_state: the other car (when there is an opponent), the solid objects on
## the car's tile, the warning sign there and the start gate posts. A hit returns before the new pose
## is stored (and before field_C8 is cleared).
func _hit_objects(other: CarSim = null) -> void:
	if other != null and (_touches(other) if plugins == null else plugins.touches.call(self, other)):
		# car_car_coll_detect_maybe: the first tick of a touch (field_C8 still clear) trades speed and
		# direction (car_car_speed_adjust_maybe, on the stored pose: car_rotate is not updated yet), and a
		# hard one wrecks both cars
		wheels.undo_pose()
		if not touching and (_car_car_speed_adjust(other) if plugins == null else plugins.car_car_speed_adjust.call(self, other)):
			if plugins == null:
				crash(1, "car")
				other.crash(1, "car")
			else:
				plugins.crash.call(self, 1, "car")
				plugins.crash.call(other, 1, "car")
		return
	var p := Vector3i((wheels.body / 64.0).floor())
	var col := p.x >> 10
	var tile_south := 29 - (p.z >> 10)
	if col < 0 or col >= TrackMap.SIZE or tile_south < 0 or tile_south >= TrackMap.SIZE:
		touching = false
		return
	for o in track_map.objects_near(col, tile_south):
		if (_collides(p, TrackMap.OBJECT_BOX, o) if plugins == null else plugins.collides.call(self, p, TrackMap.OBJECT_BOX, o)):
			wheel_angle36 -= 0x200
			if plugins == null:
				crash(1, "object")
			else:
				plugins.crash.call(self, 1, "object")
			wheels.undo_pose()
			return
	var index := track_map.sign_tiles[(29 - tile_south) * TrackMap.SIZE + col]
	if index != 0xFF and not state.signs_hit[index]:
		if (_collides(p, TrackMap.SIGN_BOX, track_map.signs[index].pos) if plugins == null else plugins.collides.call(self, p, TrackMap.SIGN_BOX, track_map.signs[index].pos)):
			state.signs_hit[index] = true
			# state_op_unk(sign + 2, -car_rotate.x, speed2 * 0x580 / 0x3C00); our heading is -car_rotate.x
			state.debris.spawn(index + 2, heading_units, (speed2 * 0x580) / 0x3C00)
	if Vector2i(col, tile_south) == track_map.gate_tile():
		for post in track_map.gate_posts():
			if (_collides(p, TrackMap.GATE_BOX, post) if plugins == null else plugins.collides.call(self, p, TrackMap.GATE_BOX, post)):
				if plugins == null:
					crash(1, "gate")
				else:
					plugins.crash.call(self, 1, "gate")
				wheels.undo_pose()
				return
	touching = false  # field_C8, cleared with the new pose


## car_car_coll_detect_maybe for this car at its new pose against `other` where it stands: the two
## collision boxes, each turned by its car's rotation.
func _touches(other: CarSim) -> bool:
	var p := _pos64()
	var o := other._pos64()
	var own := car.collide_box
	var box := other.car.collide_box
	var reach := int(own.w) + int(box.w)
	var d := Vector3i(_s16(p.x - o.x), _s16(p.y - o.y), _s16(p.z - o.z))
	if absi(d.x) > reach or absi(d.z) > reach or absi(d.y) > reach:
		return false
	if BtoVm.polar_radius(BtoVm.polar_radius(d.x, d.y), d.z) > reach:
		return false
	var own_rot := Vector3i(wheels.rot_z, wheels.rot_x, -heading_units)
	var other_rot := Vector3i(other.wheels.rot_z, other.wheels.rot_x, -other.heading_units)
	return _corners_in(p, own_rot, own, o, other_rot, box) or _corners_in(o, other_rot, box, p, own_rot, own)


## The four corners of box `a` (at `pa`, turned by `ra` = rotation z, x, y) in box `b`'s axes, each
## tested against `b`'s extent: up to its height above, within its half width and half length.
static func _corners_in(pa: Vector3i, ra: Vector3i, a: Vector4, pb: Vector3i, rb: Vector3i, b: Vector4) -> bool:
	var out := Mat14.rot_zxy(-ra.x, -ra.y, -ra.z, 0)
	var into := Mat14.rot_zxy(rb.x, rb.y, rb.z, 1)
	var bx := int(b.x)
	var by := int(b.y)
	var bz := int(b.z)
	for i in 4:
		var corner := Mat14.mul_vector(Vector3i(int(CORNER_X[i]) * int(a.x), 0, int(CORNER_Z[i]) * int(a.z)), out) + pa
		var v := Mat14.mul_vector(pb - corner, into)
		if v.y >= 0 and by >= v.y and v.x >= -bx and v.x <= bx and -bz <= v.z and bz >= v.z:
			return true
	return false


## car_car_speed_adjust_maybe (seg001.asm), called by the car that ran into `other`: both get field_C8;
## this car loses speed by the two cars' speed difference (at least 10), each car's sliding direction
## becomes the angle between them, and the impact counts as a crash above 30.
func _car_car_speed_adjust(other: CarSim) -> bool:
	touching = true
	other.touching = true
	var a_rot := -heading_units  # car_rotate.vx
	var b_rot := -other.heading_units
	var ax := BtoVm.multiply_and_scale(speed2 >> 8, BtoVm.sin_fast(a_rot))
	var bx := BtoVm.multiply_and_scale(other.speed2 >> 8, BtoVm.sin_fast(b_rot))
	var az := BtoVm.multiply_and_scale(speed2 >> 8, BtoVm.cos_fast(a_rot))
	var bz := BtoVm.multiply_and_scale(other.speed2 >> 8, BtoVm.cos_fast(b_rot))
	var impact := BtoVm.polar_radius(_s16(bx - ax), _s16(bz - az))
	if impact < 10:
		impact = 10
	var loss := _s16(0x300 * impact) >> 2
	if speed2 < (loss & 0xFFFF):
		speed2 = 0
	else:
		speed2 = (speed2 - loss) & 0xFFFF
	wheel_angle36 = _turn_between(b_rot - a_rot)
	other.wheel_angle36 = _turn_between(a_rot - b_rot)
	speed = speed2
	other.speed = other.speed2
	return impact > 0x1E


## A difference of two headings brought once towards -0x200..0x200, as car_car_speed_adjust_maybe does.
static func _turn_between(diff: int) -> int:
	var t := _s16(diff)
	if t >= 0x200:
		t -= 0x400
	if t <= -0x200:
		t = _s16(t + 0x400)
	return t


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


## The start / finish line once the car has crossed it (guide.crossings, field_CD): update_crash_state(3)
## when the car is in front of the start tile's centre along track_angle. The player's is player_op's
## label 0x17771 (TrackGuide.tail: car_posWorld1 >> 6 and the sum as long words), the opponent's
## opponent_op's own (the differences and the sum cut to words). With plugins it is plugins.finish_check
## (SimRegistry's finish_check entry), whose default is this routine.
func _finish_check() -> void:
	if is_opponent and not human:
		if guide.crossings != 0 and track_map != null:
			# past the start line: in front of the start tile's centre along the track's direction
			var vm := track_map.vm
			var now := _pos64()
			var angle: int = vm.get_var("track_angle")
			var ahead := BtoVm.multiply_and_scale(BtoVm.cos_fast(angle), _s16(vm.table_s16("trackcenterpos", vm.get_byte("startrow2")) - now.z))
			ahead += BtoVm.multiply_and_scale(BtoVm.sin_fast(angle), _s16(vm.table_s16("trackcenterpos2", vm.get_byte("startcol2")) - now.x))
			if _s16(ahead) < 0:
				if plugins == null:
					crash(3, "finish")
				else:
					plugins.crash.call(self, 3, "finish")
		return
	# TrackGuide.tail reaches label 0x17771 only with its map (track_map, set up without error)
	if guide.crossings == 0:
		return
	var vm := track_map.vm
	var car := CameraRig.car_position(self)
	var ta := vm.get_var("track_angle")
	var ahead := BtoVm.multiply_and_scale(BtoVm.cos_fast(ta), vm.table_s16("trackcenterpos", vm.get_byte("startrow2")) - car.z)
	ahead += BtoVm.multiply_and_scale(BtoVm.sin_fast(ta), vm.table_s16("trackcenterpos2", vm.get_byte("startcol2")) - car.x)
	if ahead < 0:
		if plugins == null:
			crash(3, "start line backwards")
		else:
			plugins.crash.call(self, 3, "start line backwards")


## The original's update_crash_state (seg001.asm) for this car (MplayerFlag = is_opponent): 1 hit
## something, 2 fell in water, 3 crossed the finish line, 4 the player leaves the race (Esc, the
## replay menu, the time limit), 5 a hard hit that also stops the car. Only the player's call counts
## towards the end of the race.
## With plugins the callers (CarSim, CarWheels, Race.leave for every crash(4), _finish_check) go through plugins.crash
## (SimRegistry's crash entry), whose default is this routine.
func crash(kind: int, why := "") -> void:
	if crash_state != 0:
		return
	crash_why = why
	if plugins != null:
		_crash_event(kind, why)
	var stop := false
	if kind == 1 or kind == 2 or kind == 5:  # update_crash_state: audio_function2_wrap
		state.sound_events.append([RaceState.SOUND_CRASH, 1 if is_opponent else 0])
	match kind:
		1, 5:
			stop = kind == 5
			kind = 1
			crash_state = 1
			# state_op_unk(MplayerFlag, car_rotate.x, 0); our heading is -car_rotate.x
			state.debris.spawn(1 if is_opponent else 0, -heading_units, 0)
			if not is_opponent:
				state.impact_speed = speed2  # game_impactSpeed
				state.end_ticks_needed = state.fps << 2
			elif two_players:
				state.o_impact_speed = speed2
		2:
			stop = true
			crash_state = 2
			if not is_opponent:
				state.impact_speed = speed2
				state.end_ticks_needed = state.fps << 2
			elif two_players:
				state.o_impact_speed = speed2
		3:
			crash_state = 3
			# game_frame (+ game_penalty for the player) + elapsed_time1; the race runs one more second
			# (framespersec ticks)
			if is_opponent:
				finish_frame = state.game_frame + state.elapsed_time1  # state.field_144
				if human:
					finish_frame += guide.penalty
				state.field_144 = finish_frame
			else:
				finish_frame = state.game_frame + guide.penalty + state.elapsed_time1  # state.game_total_finish
				state.total_finish = finish_frame
				state.end_ticks_needed = state.fps
		4:
			# the player leaves the race (the replay menu's Return to Evaluation and Main Menu; the
			# time limit): game_frame_in_sec = game_frames_per_sec = 1, the race ends at once
			if not is_opponent:
				state.end_ticks = 0
				state.end_ticks_needed = 1
	if stop:
		speed = 0
		speed2 = 0
	crash_frame = state.game_frame  # game_pEndFrame / game_oEndFrame
	if is_opponent:
		state.o_end_frame = crash_frame
	else:
		state.p_end_frame = crash_frame
	if state.end_kind == 0 and not is_opponent:
		state.end_kind = kind  # game_3F6autoLoadEvalFlag
	state.copy_stats()


## update_car_speed (seg001.asm): gearbox (the automatic shifts only with a rear wheel on the ground),
## the gear knob's movement, and the speed from gravity, air resistance, the engine's pull (accelerate,
## input bit 1) or the brakes (bit 2), in the original's unsigned 16 bit words. The opponent (the
## routine's flag 1) brakes twice as hard and loses pull by its driver's first `sped` value.
func _update_speed(input: int) -> void:
	var knob_step := 6 if state.fps == 20 else 12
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
			currpm = (currpm - (0x28 if state.fps != 10 else 0x50)) & 0xFFFF
		elif rear == 0:
			if currpm < car.max_rpm and updated < 0xFA00:
				delta = _s16(delta + 0x300)
		else:
			var torque: int
			if current_gear <= 1 and _s16(currpm) < 0xA28:  # jge: signed, as is the 1388h test
				torque = car.idle_torque
			else:
				torque = car.torque_curve[currpm >> 7]
			if engine_limiter_timer != 0 and _s16(currpm) < 0x1388:
				torque = (car.idle_torque + torque) >> 1
			delta = _s16(delta + (((gear_ratio_shr8 * torque) & 0xFFFF) >> 4))
			# __aFlmul(delta, 0x19), __aFuldiv by the mass: an unsigned division of the 32 bit product
			delta = _s16(((delta * 0x19) & 0xFFFFFFFF) / car.mass) >> 1
			if is_opponent and not human:
				var weaker := (((0xC8 - opponent_sped0) & 0xFFFF) >> 1) & 0xFF
				if weaker != 0:
					delta = _s16(delta - int((weaker * delta) / 0xC8))
			if delta > 0x128:
				engine_limiter_timer = 5
	elif (input & 3) == INPUT_BRAKE:
		is_accelerating = false
		engine_limiter_timer = 0
		is_braking = true
		delta = _s16(delta - (_s16(car.braking_eff << 1) if is_opponent and not human else car.braking_eff))
	else:
		is_accelerating = false
		is_braking = false
	if state.fps == 10:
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
	if on_ground and _s16(last_rpm) > _s16(currpm):  # jle on the words and their differences: signed
		if _s16(last_rpm - currpm) > 0x7D0:
			if _s16(car.idle_torque * gear_ratio_shr8) > 0x2EE0:
				engine_limiter_timer = 0x1E
		elif _s16(currpm - last_rpm) > 0x7D0:
			engine_limiter_timer = 0xA
			speed2 = (speed2 - 0x500) & 0xFFFF
	# loc_17FBF: game_topSpeed, for either car (with a second player each its own)
	if state != null:
		if two_players and is_opponent:
			if speed2 > state.o_top_speed:
				state.o_top_speed = speed2
		elif speed2 > state.top_speed:
			state.top_speed = speed2


## update_crash_state's sim event (SimPlugins.EVENTS): crash, or finish with its time.
func _crash_event(kind: int, why: String) -> void:
	if kind == 1 or kind == 2 or kind == 5:
		plugins.event("crash", self, {"crash_kind": kind, "why": why})
	elif kind == 3:
		var frame := state.game_frame + state.elapsed_time1 + (0 if is_opponent and not human else guide.penalty)
		plugins.event("finish", self, {"frame": frame})


func _begin_gear_change() -> void:
	changing_gear = true
	gear_timer = (state.fps >> 1) + state.fps
	knob_target = car.knob_points[current_gear]


func _approach(value: int, target: int, step: int) -> int:
	if absi(target - value) <= step:
		return target
	return value + step if target > value else value - step
