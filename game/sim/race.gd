class_name Race
extends RefCounted
## A race: its cars, shared state and cameras, ticked as update_gamestate
## (seg001.asm), with the start sequence, replay buffer and state copies.

var map: TrackMap
var state: RaceState
var cars: Array[CarSim] = []
var player: CarSim
## Null when racing alone; driver is the OPPn file.
var opponent: CarSim
var driver: OpponentData
## The opponent menu's second player: set before set_plugins, whose plugin then
## drives the opponent's car (CarSim.human; `driver` is a stand-in).
var human_opponent := false
## Test hook: called with 0 just before and 1 just after opponent_op.
var opponent_hook := Callable()
var camera := CameraRig.new()
## byte_4393C: 1 the truck's ramp lowers, 2 the car drives off, 0 done.
var intro_stage := 0
## word_44DCA: the truck ramp's angle, 0 raised up to 0x1C2 lowered.
var ramp_angle := 0
## Ticked after each tick; null is silent.
var sound: SoundBackend
## td16_rpl_buffer: one input per tick, game_recordedframes long.
var rpl := PackedByteArray()
## cvxptr: RST_CVX_NUM state copies, one every word_45A00 (30 s of) ticks.
const CVX_COUNT := 20
var cvx: Array = []
var _copy_names := {}  # StateCopy.take's
## More copies for quick rewinds; null without a plugin that rewinds.
var rewind_copies: RewindCopies
## word_45D3E: the full-buffer question was asked; next time it moves on.
var buffer_asked := false
## The start sequence's end or a respawn moved a car; the view clears it.
var teleported := false
## The start sequence's end set the race's clock back; the view clears it.
var clock_restarted := false
var plugins: SimPlugins
## Plugin action bits per tick beside `rpl`, only with plugins.
var rpl_bits := PackedInt64Array()
var _start_pos := Vector3.ZERO
var _start_heading := 0.0


## track_view refuses a race without a map. The opponent stays out when
## track_setup rejected the track (no route).
func _init(track_map: TrackMap, player_car: CarData, opponent_driver: OpponentData = null, opponent_car: CarData = null) -> void:
	map = track_map
	state = RaceState.new(map.vm if map != null else null)
	player = _add_car(player_car, false)
	if opponent_driver != null and opponent_car != null and map != null and map.setup_error == 0:
		driver = opponent_driver
		map.vm.load_opponent(driver.number, driver.sped, driver.path, driver.nam, driver.memory, driver.sped_at, driver.path_at)
		opponent = _add_car(opponent_car, true)
		opponent.opponent_sped0 = driver.sped[0] if driver.sped.size() > 0 else 0


## CarSim and CarWheels reference each other; break the cycle so both free.
func _notification(what: int) -> void:
	if what == NOTIFICATION_PREDELETE:
		for car in cars:
			if car != null:
				car.release()


func _add_car(data: CarData, is_opponent_car: bool) -> CarSim:
	data.num_gears = clampi(data.num_gears, 1, CarData.MAX_GEARS)  # also after a plugin's car_data filter
	var car := CarSim.new(data, state)
	car.is_opponent = is_opponent_car
	car.track_map = map
	cars.append(car)
	return car


## SimRegistry.for_race's result, given before the race is placed.
func set_plugins(sim_plugins: SimPlugins) -> void:
	if sim_plugins == null:
		return
	sim_plugins.attach_to(self)


## Racing at once from `pos`, `heading` (radians); no start or waiting.
func place(pos: Vector3, heading: float) -> void:
	_reset(pos, heading)
	state.set_input_mode(1)


## init_game_state(-1): the car stands at the start line and the race waits for
## the first input.
func start_waiting(pos: Vector3, heading: float, with_plugins := true) -> void:
	_start_pos = pos
	_start_heading = heading
	state.set_input_mode(0)
	_reset(pos, heading, with_plugins, true)
	# nothing runs while waiting, so frame.c's camera starts from these
	player.stand_at_start()
	if opponent != null:
		opponent.stand_at_start()


## Start sequence (game_replay_mode 1, byte_4393C 1) on the truck's deck.
## sim_reset runs here so attachments stay through it; skip_intro reruns it.
func begin_intro(pos: Vector3, heading: float) -> void:
	start_waiting(pos, heading, false)
	pos = player.position  # the opponent's place when starts_swapped
	var angle: int = map.vm.get_var("track_angle")
	var x := pos.x + BtoVm.multiply_and_scale(BtoVm.sin_fast(angle), -240)
	var z := pos.z + BtoVm.multiply_and_scale(BtoVm.cos_fast(angle), -240)
	player.reset(Vector3(x, 0.0, z), heading)
	player.stand_at_start(0x580)
	# frame.c draws the body (world1); the view draws `position`, the wheels'
	# average (0 until the first tick), so use the body less its usual 6 units.
	player.position_from_body()
	state.intro_active = true
	state.intro_mirrored = starts_swapped()
	intro_stage = 1
	ramp_angle = 0
	if plugins != null:
		plugins.reset(self)


func _reset(pos: Vector3, heading: float, with_plugins := true, at_line := false) -> void:
	state.reset(map.signs.size() if map != null else 0)
	intro_stage = 0
	ramp_angle = 0
	player.reset(pos, heading)
	if opponent != null:
		_place_opponent()
		if at_line and starts_swapped():
			var at := opponent.position
			opponent.reset(pos, opponent.heading_units * TAU / CarSim.TWO_PI_UNITS)
			opponent.stand_at_start()
			player.reset(at, heading)
	camera.reset(map)
	if plugins != null and with_plugins:
		plugins.reset(self)


## init_game_state: the opponent 0xD2 behind the start tile's centre, 0x24 to
## the side, facing track_angle.
func _place_opponent() -> void:
	var vm := map.vm
	var angle := vm.get_var("track_angle")
	var x := vm.table_s16("trackcenterpos2", vm.get_byte("startcol2")) \
			+ BtoVm.multiply_and_scale(BtoVm.sin_fast(angle + 0x200), 0xD2) + BtoVm.multiply_and_scale(BtoVm.sin_fast(angle + 0x300), 0x24)
	var z := vm.table_s16("trackcenterpos", vm.get_byte("startrow2")) \
			+ BtoVm.multiply_and_scale(BtoVm.cos_fast(angle + 0x200), 0xD2) + BtoVm.multiply_and_scale(BtoVm.cos_fast(angle + 0x300), 0x24)
	opponent.reset(Vector3(x, 0.0, z - CarSim.Z_OFFSET), angle * TAU / 1024.0)
	opponent.stand_at_start()


## One game tick (update_gamestate); `bits` are the tick's plugin actions.
func step(input: int, bits := 0) -> void:
	state.sound_events.clear()
	if plugins != null:
		state.plugin_bits = bits
		plugins.begin_tick()
	if state.intro_active:
		_step_intro(input)
		return
	# update_gamestate starts on the first non-zero input, then copies the state
	# every 30 seconds
	if state.input_mode == 0 and starts_race(input, bits):
		state.set_input_mode(1)
	var caller_si := 80  # update_gamestate's SI: the copy's index on a copy tick
	if state.game_frame % _cvx_interval() == 0:
		_keep_copy()
		caller_si = state.game_frame / _cvx_interval()
	if rewind_copies != null:
		rewind_copies.before_tick(self)
	if state.input_mode == 0:
		# the main loop keeps game_frame at 0 outside replays
		if state.replaying:
			state.game_frame += 1
			_count_to_race_end()
		return
	state.game_frame += 1  # update_gamestate counts the frame before player_op
	_count_to_race_end()
	if plugins != null:
		plugins.before_player()
	player.player_op(input, opponent, caller_si)
	if opponent != null:
		if opponent_hook.is_valid():
			opponent_hook.call(0)
		if opponent.human:
			opponent.player_op(plugins.opponent_input(), player, caller_si)
		else:
			opponent.opponent_op(player)
		if opponent_hook.is_valid():
			opponent_hook.call(1)
	if plugins != null:
		plugins.after_opponent(self)
	camera.step(cars)  # sub_2298C
	if plugins != null:
		plugins.after_camera()
	if state.debris.active:
		state.debris.update(int(player.wheels.body.y), state.fps)
	if plugins != null:
		plugins.tick_end(self)
	if sound != null:
		sound.tick(self)  # update_gamestate ends with audio_carstate


## Whether a waiting race starts: the player's input, or a driven opponent's
## when SimPlugins.opponent_starts_race.
func starts_race(input: int, bits: int) -> bool:
	if input != 0:
		return true
	if opponent == null or not opponent.human or plugins == null or not plugins.opponent_starts_race:
		return false
	state.plugin_bits = bits
	return plugins.opponent_input() != 0


## update_gamestate in a replay: the tick's input from td16_rpl_buffer.
func step_replay() -> void:
	var f := state.game_frame
	if plugins == null:
		step(rpl[f] if f < rpl.size() else 0)
	else:
		step(rpl[f] if f < rpl.size() else 0, rpl_bits[f] if f < rpl_bits.size() else 0)


## word_45A00: framespersec * 30.
func _cvx_interval() -> int:
	return state.fps * 30


func _keep_copy() -> void:
	if cvx.size() < CVX_COUNT:
		cvx.resize(CVX_COUNT)
	var i := state.game_frame / _cvx_interval()
	if i < CVX_COUNT:
		cvx[i] = StateCopy.take(self, _copy_names)


## init_game_state(-1): no copies (field_3F4 0), elapsed_time1 0, no inputs.
func clear_recording() -> void:
	cvx.clear()
	if rewind_copies != null:
		rewind_copies.clear()
	rpl = PackedByteArray()
	if not rpl_bits.is_empty():
		rpl_bits = PackedInt64Array()
	state.elapsed_time1 = 0
	buffer_asked = false


## restore_gamestate: the latest copy at or before `frame` unless the race is
## nearer; the caller then steps on to `frame`. Frame 0 calls `restart`.
func restore_gamestate(frame: int, restart: Callable) -> void:
	if frame == 0 and state.elapsed_time1 == 0:
		restart.call()
	elif rewind_copies != null and rewind_copies.restore(self, frame):
		return
	var cur := frame / _cvx_interval()
	cur = mini(cur, CVX_COUNT - 1)  # at 10 fps the original indexes past them
	if frame >= state.game_frame:
		while true:
			if cur * _cvx_interval() <= state.game_frame:
				return
			elif cur < cvx.size() and cvx[cur] != null:
				break
			cur -= 1
	else:  # a copy a shift emptied: the one before it, then step forward
		while cur > 0 and (cur >= cvx.size() or cvx[cur] == null):
			cur -= 1
	if cur < cvx.size() and cvx[cur] != null:
		(cvx[cur] as StateCopy).restore(self)


## update_crash_state(4): the player leaves the race (time limit, Esc, the full
## buffer's Yes, the replay panel's exits).
func leave() -> void:
	if plugins == null:
		player.crash(4)
	else:
		plugins.crash.call(player, 4, "")


## replay_unk2: 1 when the buffer first fills ("rbf", nothing kept), 2 at the
## 1500 s limit, else 0; full again, it shifts everything by 30 s.
func record(input: int, bits := 0) -> int:
	if 1500 * state.fps <= rpl.size() + state.elapsed_time1:
		leave()
		return 2
	if rpl.size() == ReplayFile.BUFFER_SIZE:
		if state.elapsed_time1 == 0 and not buffer_asked:
			buffer_asked = true
			return 1
		if cvx.size() < CVX_COUNT:
			cvx.resize(CVX_COUNT)
		var shift := _cvx_interval()
		# at 10 fps the original walks past its 20 copies; stop at the last
		var last := mini(ReplayFile.BUFFER_SIZE / shift, CVX_COUNT) - 1
		for i in last:
			cvx[i] = cvx[i + 1] if i + 1 < cvx.size() else null
			if cvx[i] != null:
				(cvx[i] as StateCopy).shift_frame(shift)
		# the original's last copy duplicates the one before; restore finds it
		if last < cvx.size():
			cvx[last] = null
		if rewind_copies != null:
			rewind_copies.shift(shift)
		rpl = rpl.slice(shift)
		if plugins != null:
			rpl_bits = rpl_bits.slice(shift)
		state.elapsed_time1 += shift
		state.game_frame -= shift
	rpl.append(input)
	if plugins != null:
		rpl_bits.resize(rpl.size() - 1)
		rpl_bits.append(bits)
	return 0


## Counts ticks after end_kind up to end_ticks_needed, one more while a crashed
## car slides; then byte_449DA. A second player's car must have ended too.
func _count_to_race_end() -> void:
	if state.end_kind == 0 or state.end_ticks >= state.end_ticks_needed:
		if state.end_kind != 0 and opponent != null and opponent.human and not state.race_over \
				and not state.replaying and not second_driving():
			state.race_over = true
		return
	state.end_ticks += 1
	if state.end_ticks == state.end_ticks_needed and not state.race_over:
		if (player.crash_state == 1 and player.speed2 != 0) or waits_respawn(player):
			state.end_ticks_needed += 1
		elif not state.replaying and not second_driving():
			state.race_over = true


## A second player's car and the player's trade start places at the line
## (drive_opponent's starts_swapped); the start truck moves with the player.
func starts_swapped() -> bool:
	return opponent != null and opponent.human and plugins != null and plugins.opponent_starts_swapped


## A second player's car is still racing or sliding after a crash.
func second_driving() -> bool:
	if opponent == null or not opponent.human:
		return false
	return opponent.crash_state == 0 or (opponent.crash_state == 1 and opponent.speed2 != 0) or waits_respawn(opponent)


## The car crashed or fell in water, and a plugin will put it back.
static func waits_respawn(car: CarSim) -> bool:
	return car.respawns and (car.crash_state == 1 or car.crash_state == 2)


## Puts `car` back at a respawn_point() it gave earlier and undoes its crash's
## race end; false once the race is over or the car has finished.
func respawn(car: CarSim, point: Dictionary) -> bool:
	if state.race_over or car.crash_state == 3:
		return false
	car.respawn(point)
	if car.is_opponent:
		state.o_end_frame = 0
	else:
		state.p_end_frame = 0
		state.impact_speed = 0
		state.end_kind = 0
		state.end_ticks = 0
		state.end_ticks_needed = 1
	teleported = true
	return true


## update_gamestate with game_replay_mode 1; ends when the car has stopped or
## at Space or Enter (get_kb_or_joy_flags & 0x30).
func _step_intro(input: int) -> void:
	state.game_frame += 1
	if sound != null:
		sound.tick(self)  # audio_carstate
	if intro_stage != 0:
		if ramp_angle < 0x1C2:
			ramp_angle += 8
		if intro_stage == 1 and ramp_angle > 0x180:
			intro_stage = 2
		if intro_stage == 2:
			var angle: int = map.vm.get_var("track_angle")
			var centre := map.gate_centre()
			var lx := floori(player.wheels.body.x) >> 6
			var lz := floori(player.wheels.body.z) >> 6
			var ahead := BtoVm.multiply_and_scale(BtoVm.cos_fast(angle), centre.y - lz) + BtoVm.multiply_and_scale(BtoVm.sin_fast(angle), centre.x - lx)
			# the start sequence passes that distance in SI to player_op
			if ahead <= 0xE4:
				if player.speed != 0:
					player.player_op(CarSim.INPUT_BRAKE, null, ahead)
				else:
					intro_stage = 0
			elif player.speed < 0x500:
				player.player_op(CarSim.INPUT_ACCELERATE, null, ahead)
			else:
				player.player_op(0, null, ahead)
	if plugins != null:
		plugins.flush()  # no stages run in the start sequence
	if intro_stage == 0 or (input & 0x30) != 0:
		skip_intro()


## Ends the start sequence (run_game: game_replay_mode 0, byte_4393C 0,
## init_game_state(-1)): the car waits at the start line, nothing recorded.
func skip_intro() -> void:
	if not state.intro_active:
		return
	teleported = true
	clock_restarted = true
	start_waiting(_start_pos, _start_heading)
	clear_recording()
