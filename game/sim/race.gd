class_name Race
extends RefCounted
## A race: the cars (the player's first), their shared state (RaceState), the cameras, and one game
## tick in the order of the original's update_gamestate (seg001.asm): count the frame and the race
## end, player_op, opponent_op, the camera's follow step (sub_2298C), the flying debris (sub_19BA0),
## the sound (audio_carstate). Also the start sequence (the truck's ramp, the car driving off), the
## waiting at the start line, the replay buffer and the state copies. No scene tree.
## Plugins (set_plugins; SimPlugins, null without: vanilla): their stages run in each racing tick
## before player_op, after opponent_op, after the camera step and at the end before audio_carstate,
## and sim_reset at init_game_state; state.plugin_bits is the tick's recorded plugin actions
## (InputRouter's tick_plugin_bits while driving, rpl_bits in a replay).
## A second player (a plugin's SimRegistry.drive_opponent; never in the original): the opponent's car
## is `human` (CarSim) and runs player_op in opponent_op's place on the plugin's input byte for the
## tick (SimPlugins.opponent_input); the race is over only once both cars have ended.

var map: TrackMap
var state: RaceState
var cars: Array[CarSim] = []
var player: CarSim
## The computer's car (null: racing alone) and its driver (OPPn file).
var opponent: CarSim
var driver: OpponentData
## The opponent menu's second player was picked (gameconfig human_opponent, a replay's sidecar): set
## before set_plugins, whose plugin then drives the opponent's car (CarSim.human; driver a stand-in).
var human_opponent := false
## Test hook (game/tools/test_opponent_diff.gd): called with 0 just before and 1 just after opponent_op.
var opponent_hook := Callable()
## The camera modes and what they follow (frame.c / seg005.asm).
var camera := CameraRig.new()
## byte_4393C: 1 while the truck's ramp lowers, 2 while the car drives itself off, 0 when done.
var intro_stage := 0
## word_44DCA: the truck ramp's angle, 0 raised up to 0x1C2 lowered.
var ramp_angle := 0
## The race's sound (Sound, the original's, or another SoundBackend; null: silent, as in the tools): tick()
## after each tick.
var sound: SoundBackend
## td16_rpl_buffer: each tick's input (game_recordedframes of them), written by record while driving
## and read by step_replay (game_replay_mode 2).
var rpl := PackedByteArray()
## cvxptr: a copy of the state every word_45A00 (30 seconds of) ticks, RST_CVX_NUM of them.
const CVX_COUNT := 20
var cvx: Array = []
## word_45D3E: the question about the full buffer has been asked (the next time it moves on).
var buffer_asked := false
## Set when the car was moved by the end of the start sequence; the view clears it.
var teleported := false
## The race's plugin side (SimPlugins), null without plugins.
var plugins: SimPlugins
## Each recorded tick's plugin action bits beside `rpl` (kept only with plugins; ReplayFile's sidecar).
var rpl_bits := PackedInt64Array()
var _start_pos := Vector3.ZERO
var _start_heading := 0.0


## `map` may be null (open, level ground; tools). With a `driver` the opponent races in
## `opponent_car` (setup_player_cars, load_opponent_data); a track the original's track_setup
## rejects has no route for it, so it stays out.
func _init(track_map: TrackMap, player_car: CarData, opponent_driver: OpponentData = null, opponent_car: CarData = null) -> void:
	map = track_map
	state = RaceState.new(map.vm if map != null else null)
	player = _add_car(player_car, false)
	if opponent_driver != null and opponent_car != null and map != null and map.setup_error == 0:
		driver = opponent_driver
		map.vm.load_opponent(driver.number, driver.sped, driver.path, driver.nam, driver.memory, driver.sped_at, driver.path_at)
		opponent = _add_car(opponent_car, true)
		opponent.opponent_sped0 = driver.sped[0] if driver.sped.size() > 0 else 0


## CarSim and its CarWheels hold each other (RefCounted, never collected): the race breaks the cycle
## when it goes, so its cars (and their track, state and plugins) go with it.
func _notification(what: int) -> void:
	if what == NOTIFICATION_PREDELETE:
		for car in cars:
			if car != null and car.wheels != null:
				car.wheels.sim = null


func _add_car(data: CarData, opponent: bool) -> CarSim:
	data.num_gears = clampi(data.num_gears, 1, CarData.MAX_GEARS)  # after a plugin's car_data filter too
	var car := CarSim.new(data, state)
	car.is_opponent = opponent
	car.track_map = map
	cars.append(car)
	return car


## The race's plugin side (SimRegistry.for_race; null: none), given before the race is placed.
func set_plugins(sim_plugins: SimPlugins) -> void:
	if sim_plugins == null:
		return
	sim_plugins.attach_to(self)


## Racing at once from `pos`, `heading` (radians): no start sequence, no waiting (tools, --place).
func place(pos: Vector3, heading: float) -> void:
	_reset(pos, heading)
	state.set_input_mode(1)


## init_game_state(-1) after the start sequence, or a start with no sequence: the car stands at the
## start line and the race waits for the first input.
func start_waiting(pos: Vector3, heading: float, with_plugins := true) -> void:
	_start_pos = pos
	_start_heading = heading
	state.set_input_mode(0)
	_reset(pos, heading, with_plugins)
	# nothing runs while waiting, so frame.c's camera starts from these
	player.stand_at_start()
	if opponent != null:
		opponent.stand_at_start()


## The start sequence (restunts.c: game_replay_mode 1, byte_4393C 1): the car starts 240 units further
## back and 0x580 (1/64 units) higher, on the truck's deck, and the ramp lowers. The plugins' reset
## (sim_reset) runs once the car stands on the deck, so what they attach stays through the sequence;
## skip_intro's init_game_state runs it again.
func begin_intro(pos: Vector3, heading: float) -> void:
	start_waiting(pos, heading, false)
	var angle: int = map.vm.get_var("track_angle")
	var x := pos.x + BtoVm.multiply_and_scale(BtoVm.sin_fast(angle), -240)
	var z := pos.z + BtoVm.multiply_and_scale(BtoVm.cos_fast(angle), -240)
	player.reset(Vector3(x, 0.0, z), heading)
	player.stand_at_start(0x580)
	# frame.c draws the car at its body position (world1), 30 units up here; the view takes `position`
	# (the wheels' average, 0 until the first tick), so show the body's height minus the usual 6 units
	# between body and wheels.
	player.position.y = player.wheels.body.y / 64.0 - 6.0
	state.intro_active = true
	intro_stage = 1
	ramp_angle = 0
	if plugins != null:
		plugins.reset(self)


func _reset(pos: Vector3, heading: float, with_plugins := true) -> void:
	state.reset(map.signs.size() if map != null else 0)
	intro_stage = 0
	ramp_angle = 0
	player.reset(pos, heading)
	if opponent != null:
		_place_opponent()
	camera.reset(map)
	if plugins != null and with_plugins:
		plugins.reset(self)


## init_game_state: the opponent stands 0xD2 behind the start tile's centre and 0x24 to the side
## across from the player's place, facing along the track (track_angle).
func _place_opponent() -> void:
	var vm := map.vm
	var angle := vm.get_var("track_angle")
	var x := vm.table_s16("trackcenterpos2", vm.get_byte("startcol2")) \
			+ BtoVm.multiply_and_scale(BtoVm.sin_fast(angle + 0x200), 0xD2) + BtoVm.multiply_and_scale(BtoVm.sin_fast(angle + 0x300), 0x24)
	var z := vm.table_s16("trackcenterpos", vm.get_byte("startrow2")) \
			+ BtoVm.multiply_and_scale(BtoVm.cos_fast(angle + 0x200), 0xD2) + BtoVm.multiply_and_scale(BtoVm.cos_fast(angle + 0x300), 0x24)
	opponent.reset(Vector3(x, 0.0, z - CarSim.Z_OFFSET), angle * TAU / 1024.0)
	opponent.stand_at_start()


## One game tick (update_gamestate); `bits` the plugins' recorded actions for it.
func step(input: int, bits := 0) -> void:
	state.sound_events.clear()
	if plugins != null:
		state.plugin_bits = bits
		plugins.begin_tick()
	if state.intro_active:
		_step_intro(input)
		return
	# update_gamestate starts the race on the first non-zero input, then keeps a copy of the state
	# every 30 seconds
	if state.input_mode == 0 and starts_race(input, bits):
		state.set_input_mode(1)
	var caller_si := 80  # update_gamestate's SI: the state copy's index on the tick it keeps one
	if state.game_frame % _cvx_interval() == 0:
		_keep_copy()
		caller_si = state.game_frame / _cvx_interval()
	if state.input_mode == 0:
		# Nothing runs while the race waits (the main loop keeps game_frame at 0 outside replays)
		if state.replaying:
			state.game_frame += 1
			_count_to_race_end()
		return
	state.game_frame += 1  # update_gamestate counts the frame before player_op
	_count_to_race_end()
	if plugins != null:
		plugins.before_player(self)
	player.player_op(input, opponent, caller_si)
	if opponent != null:
		if opponent_hook.is_valid():
			opponent_hook.call(0)
		if opponent.human:
			opponent.player_op(plugins.opponent_input(self), player, caller_si)
		else:
			opponent.opponent_op(player)
		if opponent_hook.is_valid():
			opponent_hook.call(1)
	if plugins != null:
		plugins.after_opponent(self)
	camera.step(cars)  # sub_2298C, after player_op and opponent_op while game_inputmode is not 0
	if plugins != null:
		plugins.after_camera(self)
	if state.debris.active:
		state.debris.update(int(player.wheels.body.y), state.fps)
	if plugins != null:
		plugins.tick_end(self)
	if sound != null:
		sound.tick(self)  # update_gamestate ends with audio_carstate


## update_gamestate in a replay (game_replay_mode 2): the tick's input from td16_rpl_buffer.
## Whether a waiting race starts on this tick's input: the player's (update_gamestate), or a driven
## opponent's (CarSim.human) whose entry says so (SimPlugins.opponent_starts_race), from the tick's
## plugin bits.
func starts_race(input: int, bits: int) -> bool:
	if input != 0:
		return true
	if opponent == null or not opponent.human or plugins == null or not plugins.opponent_starts_race:
		return false
	state.plugin_bits = bits
	return plugins.opponent_input(self) != 0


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
		cvx[i] = StateCopy.take(self)


## init_game_state(-1): no copies (field_3F4 0), elapsed_time1 0, nothing recorded.
func clear_recording() -> void:
	cvx.clear()
	rpl = PackedByteArray()
	if not rpl_bits.is_empty():
		rpl_bits = PackedInt64Array()
	state.elapsed_time1 = 0
	buffer_asked = false


## restore_gamestate: the race at `frame` or the latest copy before it when it is behind (with
## elapsed_time1 0, frame 0 is init_game_state(0): `restart`); a frame ahead keeps the race where
## it is unless a copy lies between. The caller runs update_gamestate on up to `frame`.
func restore_gamestate(frame: int, restart: Callable) -> void:
	if frame == 0 and state.elapsed_time1 == 0:
		restart.call()
	var cur := frame / _cvx_interval()
	if cur == CVX_COUNT:
		cur -= 1
	if frame >= state.game_frame:
		while true:
			if cur * _cvx_interval() <= state.game_frame:
				return
			elif cur < cvx.size() and cvx[cur] != null:
				break
			cur -= 1
	if cur < cvx.size() and cvx[cur] != null:
		(cvx[cur] as StateCopy).restore(self)


## replay_unk2 while driving: the tick's input into td16_rpl_buffer (game_recordedframes on by one).
## update_crash_state(4): the player leaves the race (the time limit, Esc, the full buffer's Yes, the
## replay panel's Return to Evaluation and Main Menu), through the plugins' crash entry when there are
## plugins.
func leave() -> void:
	if plugins == null:
		player.crash(4)
	else:
		plugins.crash.call(player, 4, "")


## Returns 1 when the buffer is full for the first time (the "rbf" question, nothing recorded), 2 at
## the time limit (1500 seconds: update_crash_state(4)), else 0. When full again it moves on by 30
## seconds: the copies and the inputs move down, game_frame and elapsed_time1 by as much. With plugins
## the tick's plugin action `bits` go into rpl_bits beside it.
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
		# at 10 fps the original walks past its 20 copies (undefined); the port stops at its last one
		var last := mini(ReplayFile.BUFFER_SIZE / shift, CVX_COUNT) - 1
		for i in last:
			cvx[i] = cvx[i + 1] if i + 1 < cvx.size() else null
			if cvx[i] != null:
				(cvx[i] as StateCopy).shift_frame(shift)
		# the last copy stays as the one before it (the same state); restore_gamestate finds that one
		if last < cvx.size():
			cvx[last] = null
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


## update_gamestate after counting the frame: once the player's crash or finish has set end_kind, the
## ticks since are counted up to end_ticks_needed; a crashed car (kind 1) still moving gets one tick
## more each time, otherwise the race is over (byte_449DA; only outside replays, game_replay_mode 0).
## With a second player (CarSim.human) it is over once that car has ended too (crashed and come to
## rest, in the water or finished), on the first tick after both.
func _count_to_race_end() -> void:
	if state.end_kind == 0 or state.end_ticks >= state.end_ticks_needed:
		if state.end_kind != 0 and opponent != null and opponent.human and not state.race_over \
				and not state.replaying and not _second_driving():
			state.race_over = true
		return
	state.end_ticks += 1
	if state.end_ticks == state.end_ticks_needed and not state.race_over:
		if player.crash_state == 1 and player.speed2 != 0:
			state.end_ticks_needed += 1
		elif not state.replaying and not _second_driving():
			state.race_over = true


## A second player's car is still racing (or sliding after a crash).
func _second_driving() -> bool:
	if opponent == null or not opponent.human:
		return false
	return opponent.crash_state == 0 or (opponent.crash_state == 1 and opponent.speed2 != 0)


## update_gamestate's branch for game_inputmode 0 with game_replay_mode 1, then the main loop's checks:
## the sequence ends when the car has stopped, or at Space or Enter (get_kb_or_joy_flags & 0x30).
func _step_intro(input: int) -> void:
	state.sound_events.clear()
	state.game_frame += 1
	if sound != null:
		sound.tick(self)  # update_gamestate's branch for the start sequence: audio_carstate
	if intro_stage != 0:
		if ramp_angle < 0x1C2:
			ramp_angle += 8
		if intro_stage == 1 and ramp_angle > 0x180:
			intro_stage = 2
		if intro_stage == 2:
			var angle: int = map.vm.get_var("track_angle")
			var tile := map.gate_tile()
			var cx := (tile.x << 10) + 0x200
			var cz := ((29 - tile.y) << 10) + 0x200
			var lx := floori(player.wheels.body.x) >> 6
			var lz := floori(player.wheels.body.z) >> 6
			var ahead := BtoVm.multiply_and_scale(BtoVm.cos_fast(angle), cz - lz) + BtoVm.multiply_and_scale(BtoVm.sin_fast(angle), cx - lx)
			# the start sequence holds that distance in SI when it calls player_op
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
		plugins.flush()  # the start sequence's events (no stages run in it)
	if intro_stage == 0 or (input & 0x30) != 0:
		skip_intro()


## Ends the start sequence (run_game: game_replay_mode 0, byte_4393C 0, init_game_state): the car
## waits at the start line.
func skip_intro() -> void:
	if not state.intro_active:
		return
	teleported = true
	start_waiting(_start_pos, _start_heading)
