class_name Sound
extends RefCounted
## The original's sound, run as the original's code: the sound engine (seg007, seg027-029), the
## AdLib driver (AD15.DRV, loaded from the game folder like the original does), the race's timer
## callback (frame_callback) and the per-tick car sound (audio_carstate), all translated by
## tools/gen_bto.py and run in a BtoVm of their own. The driver's port writes go to the native Opl2
## chip (native/). No scene tree: Race calls tick() after each game tick, the view pulls samples
## with render() from a thread of its own (SoundPlayer), which runs the timer callbacks at the
## original's timer rate in between; a mutex keeps the two apart.

## timer_setup_interrupt: the PIT's 1193182 Hz divided by 11977, about 99.6 callbacks a second.
const TIMER_HZ := 1193182.0 / 11977.0
## The ports the driver finds the card at (it tries 388h first, as the original AdLib).
const OPL_PORT := 0x388

var vm := BtoVm.new()
var opl: Object  # Opl2, from the native library
## The driver loaded and found the card.
var ok := false
var sample_rate := 49716
var _dir := ""
var _latch := 0
var _owed := 0.0  # samples to make before the next timer tick
var _heap_after_driver := 0
var _racing := false
var _prev_pos: Array[Vector3i] = [Vector3i.ZERO, Vector3i.ZERO]
var _prev_cam: Array[Vector3i] = [Vector3i.ZERO, Vector3i.ZERO]
var _lock := Mutex.new()


## main (seg031): audio_load_driver with the AdLib driver's name.
func _init(data_dir: String) -> void:
	_dir = data_dir
	if not ClassDB.class_exists("Opl2"):
		push_warning("No sound: the native library (Opl2) is missing.")
		return
	opl = ClassDB.instantiate("Opl2")
	sample_rate = opl.sample_rate()
	vm.enable_sound()
	vm.file_loader = _read_file
	vm.port_in = _port_in
	vm.port_out = _port_out
	_set_string("audiodriverstring", "ad15")
	vm.call_proc("audio_load_driver", [_sym("audiodriverstring"), 0, 0])
	ok = vm.regs[0] == 0
	_heap_after_driver = vm._heap
	if not ok:
		push_warning("No sound: the AdLib driver did not start (%d)." % vm.regs[0])


## The race's start (seg005, before run_game; set_frame_callback): the engine sounds of the cars.
func begin_race(race: Race) -> void:
	if not ok:
		return
	_lock.lock()
	if _racing:
		_end_race()
	vm._heap = _heap_after_driver  # the previous race's sound files are released
	var framespersec := CarSim.TICKS_PER_SECOND
	vm.set_var("framespersec", framespersec)
	vm.set_var("word_4499C", 100 / framespersec)
	vm.set_byte("gameconfig.game_opponenttype", 1 if race.opponent != null else 0)
	vm.call_proc("load_voice_file", [_sym("aEng1")])
	var eng1 := [vm.regs[0], vm.regs[2]]
	vm.call_proc("load_sfx_file", [_sym("aEng")])
	var eng := [vm.regs[0], vm.regs[2]]
	vm.call_proc("audio_add_driver_timer", [])
	vm.call_proc("audio_init_engine", [0x21, _sym("unk_3E7FC"), 0, eng1[0], eng1[1], eng[0], eng[1]])
	vm.set_var("word_43964", vm.regs[0])
	vm.set_byte("byte_459D8", 0)
	vm.set_byte("byte_42D26", 0)
	vm.set_byte("byte_42D2A", 0)
	if race.opponent != null:
		vm.call_proc("audio_init_engine", [0x20, _sym("unk_3E82C"), 0, eng1[0], eng1[1], eng[0], eng[1]])
		vm.set_var("word_4408C", vm.regs[0])
	vm.set_var("word_44D1E", 0)
	vm.set_var("word_449E4", 0)
	vm.set_var("word_443F4", 0)
	vm.set_byte("is_in_replay", 0)
	# init_game_state sets the race-end count before the timer runs frame_callback, which would take
	# 0 of 0 ticks for the race's end and silence the cars
	_race_state(race)
	# set_frame_callback
	vm.set_var("word_46468", 0)
	vm.timer_callbacks.append([BtoData.ENTRY["frame_callback"], BtoVm.CODE_SEG])
	vm.set_byte("byte_442E4", 0)
	for i in race.cars.size():
		_prev_pos[i] = _pos(race.cars[i])
		_prev_cam[i] = race.camera.vecs[i]
	_racing = true
	_lock.unlock()


## The race's end (run_game: is_in_replay = 1, audio_carstate, audio_remove_driver_timer): silence.
func end_race() -> void:
	_lock.lock()
	_end_race()
	_lock.unlock()


func _end_race() -> void:
	if not _racing:
		return
	vm.set_byte("is_in_replay", 1)
	vm.call_proc("audio_carstate", [])
	vm.call_proc("audio_remove_driver_timer", [])
	vm.timer_callbacks.erase([BtoData.ENTRY["frame_callback"], BtoVm.CODE_SEG])
	_racing = false


## update_gamestate's last step: audio_carstate on the cars' state of this tick.
func tick(race: Race) -> void:
	if not _racing:
		return
	_lock.lock()
	var base: int = BtoData.SYMBOLS["state.playerstate"]
	var f: Dictionary = BtoData.STRUCTS["CARSTATE"]
	for i in race.cars.size():
		var car := race.cars[i]
		var at: int = base if i == 0 else BtoData.SYMBOLS["state.opponentstate"]
		var pos := _pos(car)
		_w32_vec(at + f["car_posWorld1"], pos)
		_w32_vec(at + f["car_posWorld2"], _prev_pos[i])  # update_player_state copies posWorld1 there first
		_prev_pos[i] = pos
		vm._w16(at + f["car_currpm"], car.currpm)
		vm.poke(at + f["field_CF"], car.skid)
		# sub_2298C copies game_vec1 to game_vec3 before moving it
		_w16_vec(BtoData.SYMBOLS["state.game_vec3"] + i * 6, _prev_cam[i])
		_w16_vec(BtoData.SYMBOLS["state.game_vec1"] + i * 6, race.camera.vecs[i])
		_prev_cam[i] = race.camera.vecs[i]
		vm.poke(BtoData.SYMBOLS["state.field_3F7"] + i, race.camera.paths[i])
	vm.set_byte("cameramode", race.camera.mode)
	vm.set_byte("followOpponentFlag", 1 if race.state.follow_opponent else 0)
	vm.set_var("word_44D20", race.camera.path_height)
	_race_state(race)
	# the sounds started during the tick: update_crash_state and update_player_state play them only
	# outside replays and once audio_carstate has run (byte_459D8)
	for e in race.state.sound_events:
		var handle := vm.get_var("word_43964" if e[1] == 0 else "word_4408C")
		if vm.get_byte("is_in_replay") != 0:
			continue
		if e[0] == RaceState.SOUND_CRASH:
			if vm.get_byte("byte_459D8") != 0:
				vm.call_proc("audio_function2_wrap", [handle])
		else:
			vm.call_proc("audio_unk3", [e[2] & 0xFF, handle])  # it checks byte_459D8 itself
	vm.call_proc("audio_carstate", [])
	_lock.unlock()


## The race-end count and the start sequence flag, which frame_callback and audio_carstate read.
func _race_state(race: Race) -> void:
	vm.set_var("state.game_frame_in_sec", race.state.end_ticks)
	vm.set_var("state.game_frames_per_sec", race.state.end_ticks_needed)
	vm.set_byte("byte_449DA", 1 if race.state.race_over else 0)
	vm.set_byte("game_replay_mode", 1 if race.state.intro_active else 0)


## The next `frames` stereo samples, with the timer callbacks run at their rate in between.
func render(frames: int) -> PackedVector2Array:
	var out := PackedVector2Array()
	if not ok:
		out.resize(frames)
		return out
	while out.size() < frames:
		# one timer tick's worth at a time, the chip included (tick() writes to it through the
		# driver from the game's thread), so the game never waits long
		_lock.lock()
		if _owed < 1.0:
			for cb in vm.timer_callbacks.duplicate():
				vm.call_far_proc(cb[0], cb[1], [])
			_owed += sample_rate / TIMER_HZ
		var n := mini(frames - out.size(), int(_owed))
		out.append_array(opl.generate(n))
		_owed -= n
		_lock.unlock()
	return out


## car_posWorld1 in 1/64 units, as the original's 32 bit values.
func _pos(car: CarSim) -> Vector3i:
	return Vector3i(floori(car.wheels.body.x), floori(car.wheels.body.y), floori(car.wheels.body.z))


func _w32_vec(at: int, v: Vector3i) -> void:
	for k in 3:
		vm._w16(at + k * 4, v[k] & 0xFFFF)
		vm._w16(at + k * 4 + 2, (v[k] >> 16) & 0xFFFF)


func _w16_vec(at: int, v: Vector3i) -> void:
	for k in 3:
		vm._w16(at + k * 2, v[k])


func _sym(name: String) -> int:
	return BtoData.SYMBOLS[name]


func _set_string(name: String, text: String) -> void:
	var at := _sym(name)
	for i in text.length():
		vm.mem[at + i] = text.unicode_at(i)
	vm.mem[at + text.length()] = 0


## A file of the game folder, the name in any case.
func _read_file(name: String) -> PackedByteArray:
	var want := name.get_file().to_upper()
	for f in DirAccess.get_files_at(_dir):
		if f.to_upper() == want:
			return FileAccess.get_file_as_bytes(_dir.path_join(f))
	return PackedByteArray()


## The AdLib card: the status port at 388h (each read takes about a microsecond of the chip's time,
## which the driver's detection counts on), the address and data ports at 388h and 389h.
func _port_in(port: int) -> int:
	if port == OPL_PORT:
		opl.advance(4)
		return opl.status()
	return 0


func _port_out(port: int, value: int) -> void:
	if port == OPL_PORT:
		_latch = value
	elif port == OPL_PORT + 1:
		opl.write(_latch, value)
