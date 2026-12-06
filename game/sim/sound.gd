class_name Sound
extends SoundBackend
## The original's sound code (seg007, seg027-029, the .DRV, frame_callback and
## audio_carstate, by tools/gen_bto.py) run in NativeSound or GdSoundMachine.

const NATIVE := "native"
const GD := "gd"

var sample_rate := GdSoundMachine.FALLBACK_RATE
var _m: Object  # NativeSound or GdSoundMachine
## audiodriverstring: "ad15" or "mt15".
var driver := ""
var _dir := ""
var _names := {}  # upper case -> as named; listed once, as reads run under the lock
var _heap_after_driver := 0
var _heap_after_race := 0
var _race_ref: Race
var _song := false
var _racing := false
var _prev_pos: Array[Vector3i] = [Vector3i.ZERO, Vector3i.ZERO]
var _prev_cam: Array[Vector3i] = [Vector3i.ZERO, Vector3i.ZERO]
## Each car's last respawn_tick seen, and audio_carstate's engine flags for it.
var _respawned := [-1, -1]
const ENGINE_FLAGS := ["byte_42D26", "byte_42D2A"]
## note_on's AdLib patch when a plugin gives none: an organ-like tone.
const DEFAULT_PATCH := [0x21, 0x21, 0x10, 0x00, 0xF2, 0xF2, 0x54, 0x54, 0x00, 0x00, 0x08]
## The operator registers a patch sets, for modulator and carrier each.
const OPL_PATCH_REGISTERS := [0x20, 0x40, 0x60, 0x80, 0xE0]
## Each AdLib channel's modulator operator (its carrier is 3 further on).
const OPL_OPERATORS := [0x00, 0x01, 0x02, 0x08, 0x09, 0x0A, 0x10, 0x11, 0x12]
## Each channel's last B0h from note_on, without its key-on bit.
var _opl_b0 := PackedInt32Array([0, 0, 0, 0, 0, 0, 0, 0, 0])


## main (seg031): audio_load_driver; `card` is the /s switch ("ad", "mt"). The
## MT-32 needs its ROMs and the translated MT15.DRV, else it is the AdLib.
func _init(data_dir: String, kind := NATIVE, log := false, card := "ad") -> void:
	_dir = data_dir
	driver = card.to_lower() + "15"
	if not BtoData.DRIVERS.has(driver):
		push_warning("No sound card %s: the AdLib instead." % card)
		driver = "ad15"
	var roms := mt32_roms() if driver == "mt15" else PackedStringArray()
	if driver == "mt15" and not _driver_valid("mt15"):
		push_warning("The game folder's MT15.DRV is not the version translated: the AdLib instead.")
		driver = "ad15"
	if driver == "ad15" and not _ad15_valid():
		return
	if kind == NATIVE and ClassDB.class_exists("NativeSound"):
		_m = ClassDB.instantiate("NativeSound")
	elif kind == GD and ClassDB.class_exists("Opl2"):
		_m = GdSoundMachine.new(driver)
	else:
		push_warning("No sound: the native library for this platform is missing (build it with native/build.sh).")
		return
	if not _m.set_card(driver, roms):
		push_warning("No MT-32 ROMs (control and PCM, .rom or .bin) in roms/ beside the game: the AdLib instead.")
		driver = "ad15"
		if not _ad15_valid():
			return
	if kind == NATIVE:
		NativeProgram.load_into(_m, driver)
	sample_rate = _m.sample_rate()
	_m.log_ports(log)
	if _m.has_method("set_timer_symbols"):
		_m.set_timer_symbols(_sym("timer_callback_counter"), _sym("timer_copy_unk"))
	_m.set_file_loader(_read_file)
	_poke_string(_sym("audiodriverstring"), driver)
	_call("audio_load_driver", [_sym("audiodriverstring"), 0, 0])
	ok = _m.reg(0) == 0
	_heap_after_driver = _m.heap()
	if not ok:
		push_warning("No sound: the %s driver did not start (%d)." % [driver, _m.reg(0)])


func _driver_valid(key: String) -> bool:
	return _hash(_read_file(key.to_upper() + ".DRV", false)) == BtoData.DRIVER_HASHES[key]


func _ad15_valid() -> bool:
	if _driver_valid("ad15"):
		return true
	push_warning("The game folder's AD15.DRV is not the version translated: no sound.")
	return false


## Every .rom and .bin in the roms/ folder beside the game.
static func mt32_roms() -> PackedStringArray:
	var roms := LaunchFlags.content_dir("roms")
	var found := PackedStringArray()
	if not DirAccess.dir_exists_absolute(roms):
		return found
	for f in DirAccess.get_files_at(roms):
		if f.get_extension().to_lower() in ["rom", "bin"]:
			found.append(roms.path_join(f))
	return found


## seg005 before run_game, through set_frame_callback: the cars' engine sounds.
func begin_race(race: Race) -> void:
	if not ok:
		return
	_m.lock()
	if _racing:
		_end_race()
	if _song:
		_stop_song()  # its files are released with the race's
		_m.finish_waits()  # a waiting fade ends before the race's files load
	_m.set_heap(_heap_after_driver)  # the previous race's sound files are released
	_copy_track_cameras(race.map)
	var framespersec := race.state.fps
	_set_var("framespersec", framespersec)
	_set_var("word_4499C", 100 / framespersec)
	_set_byte("gameconfig.game_opponenttype", 1 if race.opponent != null else 0)
	_call("load_voice_file", [_sym("aEng1")])
	var eng1 := [_m.reg(0), _m.reg(2)]
	_call("load_sfx_file", [_sym("aEng")])
	var eng := [_m.reg(0), _m.reg(2)]
	_call("audio_add_driver_timer", [])
	_call("audio_init_engine", [0x21, _sym("unk_3E7FC"), 0, eng1[0], eng1[1], eng[0], eng[1]])
	_set_var("word_43964", _m.reg(0))
	_set_byte("byte_459D8", 0)
	for flag in ENGINE_FLAGS:
		_set_byte(flag, 0)
	if race.opponent != null:
		_call("audio_init_engine", [0x20, _sym("unk_3E82C"), 0, eng1[0], eng1[1], eng[0], eng[1]])
		_set_var("word_4408C", _m.reg(0))
	_set_var("word_44D1E", 0)
	_set_var("word_449E4", 0)
	_set_var("word_443F4", 0)
	_set_byte("is_in_replay", 0)
	# init_game_state sets the race-end count before frame_callback runs, which
	# would otherwise read 0 of 0 ticks as the race's end and silence the cars
	_race_state(race)
	# set_frame_callback
	_set_var("word_46468", 0)
	_m.add_timer_callback(BtoData.ENTRY["frame_callback"], BtoVm.CODE_SEG)
	_set_byte("byte_442E4", 0)
	var second := _heard_as_player(race)
	for i in race.cars.size():
		_prev_pos[i] = _pos(race.cars[0] if second else race.cars[i])
		_prev_cam[i] = race.camera.vecs[i]
		_respawned[i] = race.cars[i].respawn_tick
	_racing = true
	_race_ref = race
	_heap_after_race = _m.heap()
	_m.unlock()


## The original shares trackdata9 with the sound code. In cameramode 3,
## audio_carstate reads the camera's position from it.
func _copy_track_cameras(map: TrackMap) -> void:
	var at: int = (_m.r16(_sym("trackdata9") + 2) << 4) + _m.r16(_sym("trackdata9"))
	var cameras := map.vm.far_table("trackdata9")
	for i in cameras.size():
		_m.poke(at + i, cameras[i])


## run_game's end: is_in_replay = 1, audio_carstate, audio_remove_driver_timer.
func end_race() -> void:
	if not ok:
		return
	_m.lock()
	_end_race()
	_m.unlock()


func _end_race() -> void:
	if not _racing:
		return
	_set_byte("is_in_replay", 1)
	_call("audio_carstate", [])
	_call("audio_remove_driver_timer", [])
	_m.remove_timer_callback(BtoData.ENTRY["frame_callback"], BtoVm.CODE_SEG)
	_racing = false
	_race_ref = null


func set_stopped(on: bool) -> void:
	if not ok or not _racing:
		return
	_m.lock()
	_set_byte("is_in_replay", 1 if on else 0)
	_race_state(_race_ref)
	_call("audio_carstate", [])
	_m.unlock()


## update_gamestate's last step: audio_carstate on this tick's car state.
func tick(race: Race) -> void:
	if not _racing:
		return
	_m.lock()
	var base: int = BtoData.SYMBOLS["state.playerstate"]
	var f: Dictionary = BtoData.STRUCTS["CARSTATE"]
	var second := _heard_as_player(race)
	for i in race.cars.size():
		var car := race.cars[i]
		var at: int = base if i == 0 else BtoData.SYMBOLS["state.opponentstate"]
		var pos := _pos(race.cars[0] if second else car)
		_w32_vec(at + f["car_posWorld1"], pos)
		_w32_vec(at + f["car_posWorld2"], _prev_pos[i])  # update_player_state's copy
		_prev_pos[i] = pos
		_m.w16(at + f["car_currpm"], car.currpm)
		_m.poke(at + f["field_CF"], car.skid)
		# sub_2298C copies game_vec1 to game_vec3 before moving it
		_w16_vec(BtoData.SYMBOLS["state.game_vec3"] + i * 6, _prev_cam[i])
		_w16_vec(BtoData.SYMBOLS["state.game_vec1"] + i * 6, race.camera.vecs[i])
		_prev_cam[i] = race.camera.vecs[i]
		_m.poke(BtoData.SYMBOLS["state.field_3F7"] + i, race.camera.paths[i])
		if car.respawn_tick != _respawned[i]:
			# a crash stops the engine voice but keeps its flag; cleared, the
			# voice starts again in audio_carstate
			_respawned[i] = car.respawn_tick
			_set_byte(ENGINE_FLAGS[i], _get_byte(ENGINE_FLAGS[i]) & ~1)
	_set_byte("cameramode", race.camera.mode)
	_set_byte("followOpponentFlag", 1 if race.state.follow_opponent else 0)
	_set_var("word_44D20", race.camera.path_height)
	_race_state(race)
	# update_crash_state and update_player_state play them only outside replays
	# and once audio_carstate has run (byte_459D8)
	for e in race.state.sound_events:
		if e[0] >= RaceState.SOUND_PLUGIN:
			continue  # a plugin's (SoundRegistry)
		var handle := _get_var("word_43964" if e[1] == 0 else "word_4408C")
		if _get_byte("is_in_replay") != 0:
			continue
		if e[0] == RaceState.SOUND_CRASH:
			if _get_byte("byte_459D8") != 0:
				_call("audio_function2_wrap", [handle])
		else:
			_call("audio_unk3", [e[2] & 0xFF, handle])  # it checks byte_459D8 itself
	_call("audio_carstate", [])
	_m.unlock()


## frame_callback's word_46468: it counts the tick times that move run_game's
## elapsed_time2; -1 while no audio output runs the timer, the driver is
## stopped or the race is over.
func tick_clock() -> int:
	if not ok or not _racing or _race_ref.state.race_over:
		return -1
	_m.lock()
	var count: int = _m.r16(_sym("word_46468")) if _m.is_pulled() and not _m.stopped() else -1
	_m.unlock()
	return count


## audio_unk3 on the car's engine handle, as update_player_state plays a hit;
## only cars 0 and 1 have one.
func play_effect(effect: int, car: int) -> bool:
	if not _racing or not (car == 0 or (car == 1 and _race_ref.opponent != null)):
		return false
	_m.lock()
	var played := _get_byte("is_in_replay") == 0
	if played:
		_call("audio_unk3", [effect & 0xFF, _get_var("word_43964" if car == 0 else "word_4408C")])
	_m.unlock()
	return played


## AdLib patch: 11 bytes, modulator then carrier per register, then C0h; MT-32:
## a program. It shares the driver's voices, so either may cut the other.
func note_on(channel: int, note: int, velocity: int, instrument: Variant) -> bool:
	if not ok or note < 0 or note > 127:
		return false
	velocity = clampi(velocity, 1, 127)
	_m.lock()
	if driver == "mt15":
		channel &= 0x0F
		if instrument is int:
			_midi([0xC0 | channel, int(instrument) & 0x7F])
		_midi([0x90 | channel, note, velocity])
	else:
		if channel < 0 or channel > 8:
			_m.unlock()
			return false
		var freq := 440.0 * pow(2.0, (note - 69) / 12.0)
		var block := 0
		var fnum := roundi(freq * 1048576.0 / sample_rate)
		while fnum > 1023 and block < 7:
			block += 1
			fnum = roundi(freq * (1 << (20 - block)) / sample_rate)
		if fnum > 1023:  # above the OPL2's top, about 6.2 kHz
			_m.unlock()
			return false
		var patch := PackedByteArray(DEFAULT_PATCH)
		if instrument is PackedByteArray and (instrument as PackedByteArray).size() == 11:
			patch = instrument
		var op: int = OPL_OPERATORS[channel]
		for k in 5:
			var mod := int(patch[k * 2])
			var car := int(patch[k * 2 + 1])
			if k == 1:  # 40h: the carrier's level lowered by the velocity
				car = (car & 0xC0) | mini((car & 0x3F) + ((127 - velocity) >> 2), 0x3F)
			_opl(OPL_PATCH_REGISTERS[k] + op, mod)
			_opl(OPL_PATCH_REGISTERS[k] + op + 3, car)
		_opl(0xC0 + channel, patch[10])
		_opl(0xB0 + channel, 0)  # the note before let go, so the new one starts its attack
		_opl(0xA0 + channel, fnum & 0xFF)
		_opl_b0[channel] = (block << 2) | (fnum >> 8)
		_opl(0xB0 + channel, 0x20 | _opl_b0[channel])
	_m.unlock()
	return true


func note_off(channel: int, note: int) -> void:
	if not ok:
		return
	_m.lock()
	if driver == "mt15":
		_midi([0x80 | (channel & 0x0F), note & 0x7F, 0x40])
	elif channel >= 0 and channel <= 8:
		_opl(0xB0 + channel, _opl_b0[channel])
	_m.unlock()


func _opl(register: int, value: int) -> void:
	_m.write_port(GdSoundMachine.OPL_PORT, register)
	_m.write_port(GdSoundMachine.OPL_DATA, value)


func _midi(bytes: Array) -> void:
	for b in bytes:
		_m.write_port(GdSoundMachine.MPU_PORT, int(b))


## file_load_audiores (seg008); `part`: "TITL", "SLCT", "VICT" or "OVER". The
## files go after the race's, and begin_race releases them.
func play_song(song: String, voice: String, part: String) -> void:
	if not ok or not (_name_fits(voice) and _name_fits(song) and _name_fits(part)):
		return
	_m.lock()
	if _song:
		_stop_song()
	_m.finish_waits()  # a waiting fade ends before the new files load
	_m.set_heap(_heap_after_race if _racing else _heap_after_driver)
	var names := BtoVm.SONG_NAMES
	_poke_string(names, voice)
	_poke_string(names + 0x10, song)
	_poke_string(names + 0x20, part)
	_call("load_voice_file", [names])
	var vce := [_m.reg(0), _m.reg(2)]
	_call("load_song_file", [names + 0x10])
	var kms := [_m.reg(0), _m.reg(2)]
	_call("init_audio_resources", [kms[0], kms[1], vce[0], vce[1], names + 0x20])
	_call("load_audio_finalize", [_m.reg(0), _m.reg(2)])
	_song = true
	_m.unlock()


## audio_unload (seg008): audio_driver_func3F(2) fades out over 50 steps two
## timer ticks apart, then waits 50 ticks more; busy() until done.
func stop_song() -> void:
	if not ok:
		return
	_m.lock()
	_stop_song()
	_m.unlock()


func _stop_song() -> void:
	if _song:
		_call("audio_driver_func3F", [2])
		_song = false


## Not the original's: the song stops without its fade, and the MT-32 plays its
## queued messages now.
func stop_song_now() -> void:
	if not ok or not _song:
		return
	_m.lock()
	_stop_song()
	_m.finish_waits()
	if _m.has_method("flush_midi"):
		_m.flush_midi()
	_m.unlock()


func song_loaded() -> bool:
	return _song


func busy() -> bool:
	if not ok:
		return false
	_m.lock()
	var waiting: bool = _m.is_waiting()
	_m.unlock()
	return waiting


func finish_waits() -> void:
	if not ok:
		return
	_m.lock()
	_m.finish_waits()
	_m.unlock()


func advance_timer_if_idle(seconds: float) -> void:
	if not ok:
		return
	_m.lock()
	if not _m.is_pulled():
		_m.advance_timer(seconds)
	_m.unlock()


## audio_toggle_flag2 (audio_disable_flag2 stops the song's notes).
func toggle_music() -> int:
	return _toggle("audio_toggle_flag2") if ok else super()


## audio_toggle_flag6 (audio_disable_flag6 silences voices 10h-17h).
func toggle_effects() -> int:
	return _toggle("audio_toggle_flag6") if ok else super()


func _toggle(entry: String) -> int:
	_m.lock()
	_call(entry, [])
	var on: int = _m.reg(0)
	_m.unlock()
	return on


## The race-end count and replay mode for frame_callback and audio_carstate.
func _race_state(race: Race) -> void:
	# a second player still driving keeps frame_callback from ending the sound
	var held := not race.state.race_over and race.second_driving()
	_set_var("state.game_frame_in_sec", 0 if held else race.state.end_ticks)
	_set_var("state.game_frames_per_sec", race.state.end_ticks_needed)
	_set_byte("byte_449DA", 1 if race.state.race_over else 0)
	_set_byte("game_replay_mode", 2 if race.state.replaying else (1 if race.state.intro_active else 0))


## For the tools; in the game NativeSound renders on the audio thread.
func render(frames: int) -> PackedVector2Array:
	if not ok:
		var silence := PackedVector2Array()
		silence.resize(frames)
		return silence
	_m.set_timer_waits(true)
	return _m.render(frames)


## The tools compare the machines' port writes: (sample, port, value).
func log_ports(on: bool) -> void:
	if _m != null:
		_m.log_ports(on)


func port_log() -> PackedInt32Array:
	return _m.port_log() if _m != null else PackedInt32Array()


func stream() -> AudioStream:
	return _m.stream() if ok and _m.has_method("stream") else null


func started(playback: AudioStreamPlayback) -> void:
	if not ok:
		return
	_m.lock()
	_m.set_timer_waits(true)  # samples are being made, so the waits take time
	_m.unlock()


func stopped() -> void:
	if ok:
		_m.lock()
		_m.set_timer_waits(false)  # nothing moves the timer on now
		_m.finish_waits()
		_m.unlock()


func _call(entry: String, args: Array) -> void:
	_m.call_proc(BtoData.ENTRY[entry], PackedInt32Array(args))


## Not the original's: a human opponent heard at the player's position, so as
## loud (the sound engine's copy only).
func _heard_as_player(race: Race) -> bool:
	return race.opponent != null and race.opponent.human and race.plugins != null and race.plugins.opponent_heard_as_player


## car_posWorld1: the original's 32-bit values.
func _pos(car: CarSim) -> Vector3i:
	return Vector3i(floori(car.wheels.body.x), floori(car.wheels.body.y), floori(car.wheels.body.z))


func _w32_vec(at: int, v: Vector3i) -> void:
	for k in 3:
		_m.w16(at + k * 4, v[k] & 0xFFFF)
		_m.w16(at + k * 4 + 2, (v[k] >> 16) & 0xFFFF)


func _w16_vec(at: int, v: Vector3i) -> void:
	for k in 3:
		_m.w16(at + k * 2, v[k])


func _sym(name: String) -> int:
	return BtoData.SYMBOLS[name]


func _set_var(name: String, value: int) -> void:
	_m.w16(_sym(name), value)


func _set_byte(name: String, value: int) -> void:
	_m.poke(_sym(name), value)


func _get_var(name: String) -> int:
	var v: int = _m.r16(_sym(name))
	return v - 0x10000 if v >= 0x8000 else v


func _get_byte(name: String) -> int:
	return _m.peek(_sym(name))


## A file name fits its 16-byte slot: at most 12 ASCII characters.
func _name_fits(text: String) -> bool:
	return text.length() <= 12 and text.to_ascii_buffer().get_string_from_ascii() == text


func _poke_string(at: int, text: String) -> void:
	for i in text.length():
		_m.poke(at + i, text.unicode_at(i))
	_m.poke(at + text.length(), 0)


## The SHA-256 of `bytes` in hex, as gen_bto.py writes DRIVER_HASHES.
static func _hash(bytes: PackedByteArray) -> String:
	if bytes.is_empty():
		return ""
	var ctx := HashingContext.new()
	ctx.start(HashingContext.HASH_SHA256)
	ctx.update(bytes)
	return ctx.finish().hex_encode()


## Any case; a .KMS goes through GameFiles so a plugin's can stand in. `packed`:
## file_decomp_nofatal.
func _read_file(name: String, packed: bool) -> PackedByteArray:
	var want := name.get_file().to_upper()
	if _names.is_empty():
		for f in DirAccess.get_files_at(_dir):
			if not _names.has(f.to_upper()):
				_names[f.to_upper()] = f
	var path: String = _dir.path_join(_names[want]) if _names.has(want) else ""
	var song := want.ends_with(".KMS")
	if song and path == "" and GameFiles.covers(_dir.path_join(want)) and GameFiles.exists(_dir.path_join(want)):
		path = _dir.path_join(want)
	if path == "":
		return PackedByteArray()
	if GameFiles.size_of(path) > BtoVm.SOUND_MEMORY:
		push_warning("sound memory full: %s is too big" % want)
		return PackedByteArray()
	var bytes := GameFiles.read(path) if song else ResFile.read_capped(path, Pack.MAX_SIZE)
	return Pack.unpack(bytes) if packed and not bytes.is_empty() else bytes
