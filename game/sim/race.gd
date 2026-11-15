class_name Race
extends RefCounted
## A race: the cars (the player's first), their shared state (RaceState), the cameras, and one game
## tick in the order of the original's update_gamestate (seg001.asm): count the frame and the race
## end, player_op, the camera's follow step (sub_2298C), the flying debris (sub_19BA0). Also the start
## sequence (the truck's ramp, the car driving off) and the waiting at the start line. No scene tree.

var map: TrackMap
var state: RaceState
var cars: Array[CarSim] = []
var player: CarSim
## The computer's car (null: racing alone) and its driver (OPPn file).
var opponent: CarSim
var driver: OpponentData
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
## td16_rpl_buffer: each tick's input, read by step_replay (game_replay_mode 2).
var rpl := PackedByteArray()
## Set when the car was moved by the end of the start sequence; the view clears it.
var teleported := false
var _start_pos := Vector3.ZERO
var _start_seed := PackedByteArray()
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
		map.vm.load_opponent(driver.number, driver.sped, driver.path, driver.nam)
		opponent = _add_car(opponent_car, true)
		opponent.opponent_sped0 = driver.sped[0] if driver.sped.size() > 0 else 0


func _add_car(data: CarData, opponent: bool) -> CarSim:
	var car := CarSim.new(data, state)
	car.is_opponent = opponent
	car.track_map = map
	cars.append(car)
	return car


## Racing at once from `pos`, `heading` (radians): no start sequence, no waiting (tools, --place).
func place(pos: Vector3, heading: float) -> void:
	_reset(pos, heading)
	set_input_mode(1)


## init_game_state(-1) after the start sequence, or a start with no sequence: the car stands at the
## start line and the race waits for the first input.
func start_waiting(pos: Vector3, heading: float) -> void:
	_start_pos = pos
	_start_heading = heading
	set_input_mode(0)
	_reset(pos, heading)
	# nothing runs while waiting, so frame.c's camera starts from these
	player.stand_at_start()
	if opponent != null:
		opponent.stand_at_start()


## The start sequence (restunts.c: game_replay_mode 1, byte_4393C 1): the car starts 240 units further
## back and 0x580 (1/64 units) higher, on the truck's deck, and the ramp lowers.
func begin_intro(pos: Vector3, heading: float) -> void:
	start_waiting(pos, heading)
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


func set_input_mode(mode: int) -> void:
	state.set_input_mode(mode)


func _reset(pos: Vector3, heading: float) -> void:
	state.reset(map.signs.size() if map != null else 0)
	intro_stage = 0
	ramp_angle = 0
	player.reset(pos, heading)
	if opponent != null:
		_place_opponent()
	camera.reset(map)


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


## One game tick (update_gamestate).
func step(input: int) -> void:
	state.sound_events.clear()
	if state.intro_active:
		_step_intro(input)
		return
	if state.input_mode == 0:
		# Nothing runs while the race waits (the main loop keeps game_frame at 0 outside replays);
		# update_gamestate starts the race on the first non-zero input.
		if input == 0:
			if state.replaying:
				state.game_frame += 1
				_count_to_race_end()
			return
		set_input_mode(1)
	state.game_frame += 1  # update_gamestate counts the frame before player_op
	_count_to_race_end()
	player.player_op(input, opponent)
	if opponent != null:
		if opponent_hook.is_valid():
			opponent_hook.call(0)
		opponent.opponent_op(player)
		if opponent_hook.is_valid():
			opponent_hook.call(1)
	camera.step(cars)  # sub_2298C, after player_op and opponent_op while game_inputmode is not 0
	if state.debris.active:
		state.debris.update(int(player.wheels.body.y), state.fps)
	if sound != null:
		sound.tick(self)  # update_gamestate ends with audio_carstate


## update_gamestate in a replay (game_replay_mode 2): the tick's input from td16_rpl_buffer. At tick 0
## it keeps the random seed as its copy of the state does (cvxptr[0].kevinseed).
func step_replay() -> void:
	if state.game_frame == 0:
		_start_seed = state.debris.seed()
	step(rpl[state.game_frame] if state.game_frame < rpl.size() else 0)


## restore_gamestate(0)'s init_kevinrandom(state.kevinseed), after the race is back at its start.
func restore_start_seed() -> void:
	if not _start_seed.is_empty():
		state.debris.set_seed(_start_seed)


## update_gamestate after counting the frame: once the player's crash or finish has set end_kind, the
## ticks since are counted up to end_ticks_needed; a crashed car (kind 1) still moving gets one tick
## more each time, otherwise the race is over (byte_449DA; only outside replays, game_replay_mode 0).
func _count_to_race_end() -> void:
	if state.end_kind == 0 or state.end_ticks >= state.end_ticks_needed:
		return
	state.end_ticks += 1
	if state.end_ticks == state.end_ticks_needed and not state.race_over:
		if player.crash_state == 1 and player.speed2 != 0:
			state.end_ticks_needed += 1
		elif not state.replaying:
			state.race_over = true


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
			if ahead <= 0xE4:
				if player.speed != 0:
					player.player_op(CarSim.INPUT_BRAKE)
				else:
					intro_stage = 0
			elif player.speed < 0x500:
				player.player_op(CarSim.INPUT_ACCELERATE)
			else:
				player.player_op(0)
	if intro_stage == 0 or (input & 0x30) != 0:
		skip_intro()


## Ends the start sequence (run_game: game_replay_mode 0, byte_4393C 0, init_game_state): the car
## waits at the start line.
func skip_intro() -> void:
	if not state.intro_active:
		return
	teleported = true
	start_waiting(_start_pos, _start_heading)
