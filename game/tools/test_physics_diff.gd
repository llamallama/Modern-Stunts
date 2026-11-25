extends HeadlessTool
## CarSim's wheels.move() and _hit_objects() against update_player_state
## (seg001) in BtoVm, each tick from CarSim's state so no difference carries.

var _vm: BtoVm
var _race: Race
var _driver: OpponentData
var _contacts := 0
var _sim: CarSim
var _car: CarData
var _state := 0
var _simd := 0
var _f: Dictionary
var _pre := {}
var _tick := 0
var _bad := 0
var _fields_bad := {}
var _show := 10
var _hooked := 0
var _moved := 0
var _crashes := 0
var _context := ""
var _local := 0
var _from := 0  # RPL mode's FROM
var _traced := false
## Ticks ending in the "5 passes" crash: carState_rc_op then reads var_16 words
## left on the stack, so suspension and pose are not the routine's alone.
var _undefined := 0
## Ticks where a stopped car's wheel went under a plane: the original then reads
## a wheel angle left on the stack.
var _stale := 0


func _init() -> void:
	var dir := OS.get_environment("STUNTS_DIR")
	_car = CarData.load_car(dir, "COUN")
	if OS.get_environment("OPP") != "":
		_driver = OpponentData.load_driver(dir, int(OS.get_environment("OPP")))
		if _driver == null:
			print("cannot load opponent ", OS.get_environment("OPP"))
			finish(2)
			return
	var pre := ResFile.load_file(dir + "GAME.PRE")
	if pre == null:
		print("no GAME.PRE in STUNTS_DIR")
		finish(2)
		return
	_state = BtoData.SYMBOLS["state.playerstate"]
	_simd = BtoData.SYMBOLS["simd_player"]
	_f = BtoData.STRUCTS["CARSTATE"]
	if OS.get_environment("SHOW") != "":
		_show = int(OS.get_environment("SHOW"))
	var elements := OS.get_environment("ELEMENTS") != "" or OS.get_environment("TERRAIN") != ""
	if OS.get_environment("RPL") == "" and not elements and _load_track(dir) == null:
		print("cannot read the track")
		finish(2)
		return
	if OS.get_environment("RPL") != "":
		if not _run_rpl(dir, pre):
			return
		print("%d ticks, %d compared (the original's routine moved the car on %d and called update_crash_state on %d), %d differ, not comparable: %d five-pass crash ticks, %d stopped-car ticks using a stale wheel angle; fields: %s" % [_tick, _hooked, _moved, _crashes, _bad, _undefined, _stale, str(_fields_bad)])
		finish(2 if _hooked == 0 else (0 if _bad == 0 else 1))
		return
	if elements:
		_run_elements(pre)
	elif OS.get_environment("RANDOM") != "":
		_run_random(dir, pre)
	elif OS.get_environment("EXTRA") != "":
		_run_extra(dir, pre)
	else:
		_run_track(dir, pre)
	if _driver != null:
		print("opponent %d: %d ticks with the cars touching" % [_driver.number, _contacts])
	print("%d ticks, %d compared (the original's routine moved the car on %d and called update_crash_state on %d), %d differ, not comparable: %d five-pass crash ticks, %d stopped-car ticks using a stale wheel angle; fields: %s" % [_tick, _hooked, _moved, _crashes, _bad, _undefined, _stale, str(_fields_bad)])
	finish(2 if _hooked == 0 else (0 if _bad == 0 else 1))


## RPL: the replay's drive (Race.step_replay); false after finish(2) when it
## cannot be read.
func _run_rpl(dir: String, pre: ResFile) -> bool:
	var path := OS.get_environment("RPL")
	_from = int(OS.get_environment("FROM"))
	var r := ReplayFile.load_file(path if path.begins_with("/") else dir + path)
	if r == null:
		print("cannot read the replay ", path)
		finish(2)
		return false
	_car = CarData.load_car(StuntsData.car_dir(dir, r.player_car), r.player_car)
	var opp_car: CarData = null
	if r.opponent != 0:
		_driver = OpponentData.load_driver(dir, r.opponent)
		opp_car = CarData.load_car(StuntsData.car_dir(dir, r.opponent_car), r.opponent_car)
		if _driver == null or opp_car == null:
			print("cannot load the replay's opponent")
			finish(2)
			return false
	var map := TrackMap.create(r.track, pre.chunks["wall"], pre.chunks["plan"])
	var begin := _start_of(map)
	var heading: float = begin[1]
	var start: Vector3 = begin[0] - Vector3(sin(heading), 0.0, cos(heading)) * 210.0 + Vector3(cos(heading), 0.0, -sin(heading)) * 36.0
	_vm = map.vm
	_race = Race.new(map, _car, _driver, opp_car)
	_race.state.fps = r.fps
	_race.state.replaying = true
	_race.rpl = r.inputs
	_sim = _race.player
	_sim.automatic = r.player_transmission != 0
	_race.start_waiting(start, heading)
	_load_simd()
	_vm.set_var("framespersec", r.fps)
	_vm.set_byte("gameconfig.game_opponenttype", r.opponent)
	_vm.set_byte("game_replay_mode", 2)
	_vm.set_byte("is_in_replay", 1)  # skips the sound call
	_sim.tick_hook = _hook
	print("replay: car %s, opponent %d, track %s, %d fps, %d frames" % [r.player_car, r.opponent, r.track_name, r.fps, r.frames])
	for t in r.frames:
		_context = "rpl t%d" % t
		_local = t
		_tick += 1
		_race.step_replay()
	print("end: frame %d pos %s mph %.0f crash %d %s finish %d" % [_race.state.game_frame, str(Vector3i(_sim.wheels.body / 64.0)), _sim.mph(), _sim.crash_state, _sim.crash_why, _sim.finish_frame])
	return true


## A scripted drive from the start line of a track.
func _run_track(dir: String, pre: ResFile) -> void:
	var map := TrackMap.create(_load_track(dir), pre.chunks["wall"], pre.chunks["plan"])
	var start := Vector3.ZERO
	var heading := 0.0
	for r in Track.SIZE:
		for c in Track.SIZE:
			var item := map.item_at(c, r)
			if TrackMap.START_ELEMENTS.has(item):
				start = Vector3((c + 0.5) * 1024.0, 0.0, (r + 0.5) * 1024.0 - CarSim.Z_OFFSET)
				heading = int(TrackMap.START_ELEMENTS[item]) * TAU / 1024.0
	_begin(map, start, heading)
	var script := [[200, 1], [60, 1 | 4], [100, 1], [80, 1 | 8], [150, 1], [100, 2], [80, 0]]
	if OS.get_environment("SCRIPT") != "":
		script = []
		for part in OS.get_environment("SCRIPT").split(","):
			script.append([int(part.split(":")[0]), int(part.split(":")[1])])
	if _driver != null:
		script = [[int(OS.get_environment("TICKS")) if OS.get_environment("TICKS") != "" else 3000, -1]]
		# the player's start place (210 back, 36 aside), beside the opponent
		start += Vector3(-sin(heading) * 210.0 + cos(heading) * 36.0, 0.0, -cos(heading) * 210.0 - sin(heading) * 36.0)
		_begin(map, start, heading)
	for part in script:
		for t in part[0]:
			_tick += 1
			_race.step(part[1] if part[1] >= 0 else _chase())
			if _driver != null and _sim.crash_state != 0 and _sim.speed2 == 0:
				_begin(map, start, heading)
	print("end: pos %s mph %.0f crash %d %s" % [str(Vector3i(_sim.wheels.body / 64.0)), _sim.mph(), _sim.crash_state, _sim.crash_why])


func _load_track(dir: String) -> Track:
	var track_name := OS.get_environment("TRACK")
	return Track.load_file(dir + "DEFAULT.TRK" if track_name == "" else ProjectSettings.globalize_path("res://../tracks/") + track_name)


func _start_of(map: TrackMap) -> Array:
	for r in Track.SIZE:
		for c in Track.SIZE:
			var item := map.item_at(c, r)
			if TrackMap.START_ELEMENTS.has(item):
				return [Vector3((c + 0.5) * 1024.0, 0.0, (r + 0.5) * 1024.0 - CarSim.Z_OFFSET), int(TrackMap.START_ELEMENTS[item]) * TAU / 1024.0]
	return [Vector3(15360, 0, 15360 - CarSim.Z_OFFSET), 0.0]


## Random throttle, brake and steering from TRACK's start line, back to the line
## once a crashed car has come to rest.
func _run_random(dir: String, pre: ResFile) -> void:
	var rng := RandomNumberGenerator.new()
	rng.seed = int(OS.get_environment("SEED")) if OS.get_environment("SEED") != "" else 1
	var track := _load_track(dir)
	var map := TrackMap.create(track, pre.chunks["wall"], pre.chunks["plan"])
	var begin := _start_of(map)
	_begin(map, begin[0], begin[1])
	var input := 1
	var hold := 0
	var restarts := 0
	for t in int(OS.get_environment("RANDOM")):
		if hold == 0:
			hold = rng.randi_range(5, 60)
			var throttle: int = [1, 1, 1, 1, 0, 2][rng.randi_range(0, 5)]
			var steer: int = [0, 0, 4, 8][rng.randi_range(0, 3)]
			input = throttle | steer
		hold -= 1
		_context = "random t%d restart %d" % [t, restarts]
		_local = t
		_tick += 1
		_race.step(input)
		if _sim.crash_state != 0 and _sim.speed2 == 0 and _sim.speed == 0:
			restarts += 1
			map = TrackMap.create(track, pre.chunks["wall"], pre.chunks["plan"])
			_begin(map, begin[0] + Vector3(rng.randi_range(-60, 60), 0, 0), begin[1] + rng.randf_range(-0.3, 0.3))
	print("random drive: %d restarts after crashes" % restarts)


## Drives into TRACK's start gate posts, every warning sign and the four map
## edges.
func _run_extra(dir: String, pre: ResFile) -> void:
	var track := _load_track(dir)
	var map := TrackMap.create(track, pre.chunks["wall"], pre.chunks["plan"])
	var begin := _start_of(map)
	var runs := []  # [label, start, heading, ticks, mph]
	var h0: float = begin[1]
	for back in [0.0, PI]:
		var h: float = h0 + back
		var fwd := Vector3(sin(h), 0, cos(h))
		var side := Vector3(cos(h), 0, -sin(h))
		for lane in [-140, -126, -110, 110, 126, 140, 0]:
			runs.append(["gate lane %d dir %d" % [lane, int(back * 100)], begin[0] - fwd * 500.0 + side * float(lane), h, 90, 50.0])
	for i in map.signs.size():
		var at := Vector3(map.signs[i].pos.x, 0, map.signs[i].pos.z - CarSim.Z_OFFSET)
		for quarter in 4:
			var h := quarter * TAU / 4.0
			var fwd := Vector3(sin(h), 0, cos(h))
			for lane in [-12, 0, 12]:
				runs.append(["sign %d q%d lane %d" % [i, quarter, lane], at - fwd * 450.0 + Vector3(cos(h), 0, -sin(h)) * float(lane), h, 80, 50.0])
	for quarter in 4:
		var h := quarter * TAU / 4.0
		var fwd := Vector3(sin(h), 0, cos(h))
		for across in [3000.0, 15360.0, 27000.0]:
			var centre := Vector3(15360, 0, 15360 - CarSim.Z_OFFSET)
			var side := Vector3(cos(h), 0, -sin(h))
			runs.append(["edge q%d at %d" % [quarter, int(across)], centre + fwd * 12400.0 + side * (across - 15360.0), h, 220, 90.0])
	for run in runs:
		if OS.get_environment("ONLY") != "" and not str(run[0]).contains(OS.get_environment("ONLY")):
			continue
		var m := TrackMap.create(track, pre.chunks["wall"], pre.chunks["plan"])
		_begin(m, run[1], run[2])
		var before := _bad
		for t in run[3]:
			if _sim.mph() < run[4] and _sim.crash_state == 0:
				_sim.speed = int(run[4] * 256)
				_sim.speed2 = _sim.speed
			_context = run[0]
			_local = t
			_tick += 1
			_sim.wheels.debug = OS.get_environment("DBGTICK") != "" and int(OS.get_environment("DBGTICK")) == t
			_race.step(CarSim.INPUT_ACCELERATE)
		if _bad != before or OS.get_environment("VERBOSE") != "":
			print("%s: %d ticks differ, end pos %s crash %d %s" % [run[0], _bad - before, str(Vector3i(_sim.wheels.body / 64.0)), _sim.crash_state, _sim.crash_why])
	print("extra: %d runs (gate, %d signs, edges)" % [runs.size(), map.signs.size()])


## Every element (or terrain id) alone on an empty map, driven into from four
## directions on several lanes, so walls, objects and structures get hit.
func _run_elements(pre: ResFile) -> void:
	# configs: [element id (0 = empty tile), terrain id of the tile]
	var configs: Array = []
	if OS.get_environment("TERRAIN") != "":
		# each terrain id under every one of TERRAIN_ITEMS (default empty, road N-S,
		# road E-W)
		var only := -1 if OS.get_environment("TERRAIN") == "all" else int(OS.get_environment("TERRAIN"))
		var items: Array = [0, 4, 5]
		if OS.get_environment("TERRAIN_ITEMS") != "":
			items = []
			for t in OS.get_environment("TERRAIN_ITEMS").split(","):
				items.append(int(t))
		for terrain_id in range(1, TrackObjects.TERRAIN.size()):
			if only >= 0 and terrain_id != only:
				continue
			for item in items:
				configs.append([item, terrain_id])
	elif OS.get_environment("ELEMENTS") == "all":
		for i in range(1, TrackObjects.TABLE.size()):
			if not str(TrackObjects.TABLE[i][0]).begins_with("?"):
				configs.append([i, 0])
	else:
		for t in OS.get_environment("ELEMENTS").split(","):
			configs.append([int(t), 0])
	var mph := float(OS.get_environment("SPEED")) if OS.get_environment("SPEED") != "" else 60.0
	var lanes: Array = []
	for t in (OS.get_environment("LANES") if OS.get_environment("LANES") != "" else "0,-150,150,-300,300,-450,450").split(","):
		lanes.append(float(t))
	for config in configs:
		var id: int = config[0]
		var obj: Array = TrackObjects.TABLE[id] if id != 0 else ["empty", 0, 0, 0, 0, 0]
		var track := Track.new()
		track.items.resize(900)
		track.terrain.resize(900)
		var span: int = obj[4]
		track.items[14 * 30 + 14] = id
		if config[1] != 0:
			track.terrain[(29 - 14) * 30 + 14] = config[1]
		if span & 1:
			track.items[13 * 30 + 14] = 0xFE
		if span & 2:
			track.items[14 * 30 + 15] = 0xFF
		if span == 3:
			track.items[13 * 30 + 15] = 0xFD
		var before := _bad
		var crashes_before := _crashes
		for quarter in 4:
			if OS.get_environment("QUARTERS") != "" and not str(quarter) in OS.get_environment("QUARTERS").split(","):
				continue
			var h := quarter * TAU / 4.0
			var fwd := Vector2(sin(h), cos(h))
			var perp := Vector2(fwd.y, -fwd.x)
			# plus one lane aimed at every solid point of the element
			var all_lanes := lanes.duplicate()
			var probe_map := TrackMap.create(track, pre.chunks["wall"], pre.chunks["plan"])
			var probe_center: Vector2 = probe_map.element_at(14, 14)[1]
			for tile in [Vector2i(14, 14), Vector2i(14, 13), Vector2i(15, 14), Vector2i(15, 13)]:
				for o in probe_map.objects_near(tile.x, 29 - tile.y):
					var aimed := float(roundi((Vector2(o.x, o.z) - probe_center).dot(perp)))
					if not all_lanes.has(aimed):
						all_lanes.append(aimed)
			for lane in all_lanes:
				var map := TrackMap.create(track, pre.chunks["wall"], pre.chunks["plan"])
				var center: Vector2 = map.element_at(14, 14)[1]
				var start: Vector2 = center - fwd * 1300.0 + perp * lane
				_begin(map, Vector3(start.x, 0, start.y - CarSim.Z_OFFSET), h)
				_context = "%d %s terrain %d q%d lane %d" % [id, obj[0], config[1], quarter, int(lane)]
				for t in int(110.0 * maxf(1.0, 60.0 / mph)):  # a slower car takes longer to get there
					_local = t
					if _sim.mph() < mph and _sim.crash_state == 0:
						_sim.speed = int(mph * 256)
						_sim.speed2 = _sim.speed
					_tick += 1
					_sim.wheels.debug = OS.get_environment("DBGTICK") != "" and int(OS.get_environment("DBGTICK")) == t
					_race.step(CarSim.INPUT_ACCELERATE)
		print("%3d %s%s: %d ticks differ, crashes in the original's routine %d" % [id, obj[0], (" on terrain %d" % config[1]) if config[1] != 0 else "", _bad - before, _crashes - crashes_before])


## The player steers at the opponent at full throttle.
func _chase() -> int:
	var d := (_race.opponent.wheels.body - _sim.wheels.body) / 64.0
	var off := wrapf(atan2(d.x, d.z) - _sim.heading_units * TAU / 1024.0, -PI, PI)
	var input := CarSim.INPUT_ACCELERATE
	if off > 0.08:
		input |= CarSim.INPUT_STEER_RIGHT
	elif off < -0.08:
		input |= CarSim.INPUT_STEER_LEFT
	return input


func _begin(map: TrackMap, start: Vector3, heading: float) -> void:
	_vm = map.vm
	_race = Race.new(map, _car, _driver, _car)
	_sim = _race.player
	_race.place(start, heading)
	_load_simd()
	_vm.set_var("framespersec", _race.state.fps)
	_vm.set_byte("gameconfig.game_opponenttype", _driver.number if _driver != null else 0)
	_vm.set_byte("is_in_replay", 1)  # skips the sound call
	_sim.tick_hook = _hook


func _w16(offset: int, value: int) -> void:
	_vm._w16(_state + offset, value)


func _r16(offset: int) -> int:
	return _vm._r16s(_state + offset)


func _w32(offset: int, value: int) -> void:
	_vm._w16(_state + offset, value & 0xFFFF)
	_vm._w16(_state + offset + 2, (value >> 16) & 0xFFFF)


func _r32(offset: int) -> int:
	return _vm._r32s(_state + offset)


## The car data update_player_state reads.
func _load_simd() -> void:
	var s: Dictionary = BtoData.STRUCTS["SIMD"]
	for i in 4:
		var w := _car.wheel_coords[i]
		_vm._w16(_simd + s["wheel_coords"] + i * 6, int(w.x))
		_vm._w16(_simd + s["wheel_coords"] + i * 6 + 2, int(w.y))
		_vm._w16(_simd + s["wheel_coords"] + i * 6 + 4, int(w.z))
	var box := _car.collide_box
	for i in 4:
		_vm._w16(_simd + s["collide_points"] + i * 2, int(box[i]))
	_vm._w16(_simd + s["car_height"], _car.car_height)
	var opp_simd: int = BtoData.SYMBOLS["simd_opponent"]
	for i in 4:
		_vm._w16(opp_simd + s["collide_points"] + i * 2, int(box[i]))


func _snapshot() -> Dictionary:
	var w := _sim.wheels
	return {
		"pos": Vector3i(w.body), "rot": Vector3i(-_sim.heading_units, w.rot_x, w.rot_z),
		"speed2": _sim.speed2, "angle36": _sim.wheel_angle36, "angle40": _sim.front_wheel_angle, "angle_z": _sim.angle_z,
		"rc1": _sim.wheel_fall.duplicate(), "rc2": w.rc2.duplicate(), "rc4": w.rc4.duplicate(), "rc5": w.rc5.duplicate(),
		"whl1": w.whl1.duplicate(), "whl2": w.whl2.duplicate(), "surf": _sim.surface_whl.duplicate(),
		"crash": _sim.crash_state, "gravity": _sim.pseudo_gravity, "speed": _sim.speed, "c8": _sim.touching,
		"opp": _opponent_snapshot(),
	}


## The opponent fields the car-car collision routines read and write.
func _opponent_snapshot() -> Dictionary:
	var o := _race.opponent
	if o == null:
		return {}
	return {"pos": Vector3i(o.wheels.body), "rot": Vector3i(-o.heading_units, o.wheels.rot_x, o.wheels.rot_z), "speed": o.speed,
			"speed2": o.speed2, "angle36": o.wheel_angle36, "c8": o.touching, "crash": o.crash_state}


func _hook(stage: int) -> void:
	if _from > 0 and _local < _from:
		return  # RPL with FROM: only the port runs before that tick
	if stage == 2 or stage < 0:
		return  # checked by test_guide_diff.gd and test_opponent_diff.gd
	if stage == 0:
		_pre = _snapshot()
		_pre["on_ground"] = _sim.on_ground
		return
	var port := _snapshot()
	# the original's routine from the same starting state
	var p := _pre
	_w32(_f["car_posWorld1"], p.pos.x)
	_w32(_f["car_posWorld1"] + 4, p.pos.y)
	_w32(_f["car_posWorld1"] + 8, p.pos.z)
	for i in 3:
		_w16(_f["car_rotate"] + i * 2, p.rot[i])
	_w16(_f["car_speed2"], p.speed2)
	_w16(_f["car_36MwhlAngle"], p.angle36)
	_w16(_f["car_40MfrontWhlAngle"], p.angle40)
	_w16(_f["car_angle_z"], p.angle_z)
	var front := 0
	var rear := 0
	for i in 4:
		_w16(_f["car_rc1"] + i * 2, p.rc1[i])
		_w16(_f["car_rc2"] + i * 2, p.rc2[i])
		_w16(_f["car_rc3"] + i * 2, 0)
		_w16(_f["car_rc4"] + i * 2, p.rc4[i])
		_w16(_f["car_rc5"] + i * 2, p.rc5[i])
		for k in 3:
			_w16(_f["car_whlWorldCrds1"] + i * 6 + k * 2, int(p.whl1[i][k]))
			_w16(_f["car_whlWorldCrds2"] + i * 6 + k * 2, int(p.whl2[i][k]))
		_vm.mem[_state + _f["car_surfaceWhl"] + i] = p.surf[i]
		if i < 2:
			front += p.surf[i]
		else:
			rear += p.surf[i]
	_vm.mem[_state + _f["car_sumSurfFrontWheels"]] = front
	_vm.mem[_state + _f["car_sumSurfRearWheels"]] = rear
	_vm.mem[_state + _f["car_sumSurfAllWheels"]] = (front + rear) if p.on_ground else 0
	_vm.mem[_state + _f["field_CF"]] = 0
	_vm.mem[_state + _f["car_crashBmpFlag"]] = p.crash
	_w16(_f["car_speed"], p.speed)
	_vm.mem[_state + _f["field_C8"]] = 1 if p.c8 else 0
	var opp_state: int = BtoData.SYMBOLS["state.opponentstate"]
	if not p.opp.is_empty():
		for i in 3:
			_vm._w16(opp_state + _f["car_posWorld1"] + i * 4, p.opp.pos[i] & 0xFFFF)
			_vm._w16(opp_state + _f["car_posWorld1"] + i * 4 + 2, (p.opp.pos[i] >> 16) & 0xFFFF)
			_vm._w16(opp_state + _f["car_rotate"] + i * 2, p.opp.rot[i])
		_vm._w16(opp_state + _f["car_speed"], p.opp.speed)
		_vm._w16(opp_state + _f["car_speed2"], p.opp.speed2)
		_vm._w16(opp_state + _f["car_36MwhlAngle"], p.opp.angle36)
		_vm.mem[opp_state + _f["field_C8"]] = 1 if p.opp.c8 else 0
		_vm.mem[opp_state + _f["car_crashBmpFlag"]] = p.opp.crash
	_vm.set_var("state.game_inputmode", _sim.state.input_mode)
	_vm.set_byte("game_replay_mode", 1 if _sim.state.intro_active else 0)
	_vm.tracing = OS.get_environment("TRACE") != "" and not _traced
	_vm.trace.clear()
	_vm.watch_log.clear()
	if _vm.tracing and _vm.watches.is_empty():
		# WATCH="label:off,off;...": local words (bp offsets) logged at labels
		for part in OS.get_environment("WATCH").split(";", false):
			var label := part.split(":")[0]
			var offs := []
			for o in part.split(":")[1].split(","):
				offs.append(int(o))
			for pc in BtoData.UPS_LABELS:
				if BtoData.UPS_LABELS[pc] == label:
					_vm.watches[pc] = offs
	_vm.run_player_tick()
	_vm.tracing = false
	_hooked += 1
	var diffs := PackedStringArray()
	var asm_pos := Vector3i(_r32(_f["car_posWorld1"]), _r32(_f["car_posWorld1"] + 4), _r32(_f["car_posWorld1"] + 8))
	if asm_pos != p.pos:
		_moved += 1
	if not _vm.crash_calls.is_empty():
		_crashes += 1
	_check(diffs, "pos", asm_pos, port.pos)
	_check(diffs, "rot", Vector3i(_r16(_f["car_rotate"]), _r16(_f["car_rotate"] + 2), _r16(_f["car_rotate"] + 4)), Vector3i(_wrap(port.rot.x), port.rot.y, port.rot.z))
	_check(diffs, "angle36", _r16(_f["car_36MwhlAngle"]), port.angle36)
	_check(diffs, "gravity", _r16(_f["car_pseudoGravity"]), port.gravity)
	for i in 4:
		_check(diffs, "rc1[%d]" % i, _r16(_f["car_rc1"] + i * 2), port.rc1[i])
		_check(diffs, "rc2[%d]" % i, _r16(_f["car_rc2"] + i * 2), port.rc2[i])
		_check(diffs, "rc4[%d]" % i, _r16(_f["car_rc4"] + i * 2), port.rc4[i])
		_check(diffs, "rc5[%d]" % i, _r16(_f["car_rc5"] + i * 2), port.rc5[i])
		_check(diffs, "whl1[%d]" % i, Vector3i(_r16(_f["car_whlWorldCrds1"] + i * 6), _r16(_f["car_whlWorldCrds1"] + i * 6 + 2), _r16(_f["car_whlWorldCrds1"] + i * 6 + 4)), Vector3i(port.whl1[i]))
		_check(diffs, "whl2[%d]" % i, Vector3i(_r16(_f["car_whlWorldCrds2"] + i * 6), _r16(_f["car_whlWorldCrds2"] + i * 6 + 2), _r16(_f["car_whlWorldCrds2"] + i * 6 + 4)), Vector3i(port.whl2[i]))
		_check(diffs, "surf[%d]" % i, _vm.mem[_state + _f["car_surfaceWhl"] + i], port.surf[i])
	if not p.opp.is_empty():
		_check(diffs, "speed2", _r16(_f["car_speed2"]) & 0xFFFF, port.speed2)
		_check(diffs, "speed", _r16(_f["car_speed"]) & 0xFFFF, port.speed)
		_check(diffs, "c8", _vm.mem[_state + _f["field_C8"]] != 0, port.c8)
		var o := _race.opponent
		var asm_opp_crash := false
		for i in _vm.crash_calls.size():
			if _vm.crash_flags[i] == 1:
				asm_opp_crash = true
		if p.opp.crash == 0 and asm_opp_crash != (o.crash_state != 0):
			diffs.append("opp crash: asm %s port %d" % [str(_vm.crash_calls), o.crash_state])
		if port.c8:
			_contacts += 1  # the car-car branch ran (field_C8 stays set until a free move)
		_check(diffs, "opp speed2", _vm._r16(opp_state + _f["car_speed2"]), o.speed2)
		_check(diffs, "opp speed", _vm._r16(opp_state + _f["car_speed"]), o.speed)
		_check(diffs, "opp angle36", _vm._r16s(opp_state + _f["car_36MwhlAngle"]), o.wheel_angle36)
		_check(diffs, "opp c8", _vm.mem[opp_state + _f["field_C8"]] != 0, o.touching)
	var asm_crash := _vm.crash_flags.has(0)
	var port_crash: bool = p.crash == 0 and port.crash != 0
	if p.crash == 0 and asm_crash != port_crash:
		diffs.append("crash: asm %s port %s (%s)" % [str(_vm.crash_calls), str(port.crash), _sim.crash_why])
	if not diffs.is_empty() and _sim.wheels.stale_angle_used:
		_stale += 1
		# the stale angle feeds only the player's wheels and motion
		var kept := PackedStringArray()
		for d in diffs:
			if d.begins_with("opp") or d.begins_with("crash"):
				kept.append(d)
		diffs = kept
	# both gave up after five wheel passes: var_2 is at bp - 2, and bp is
	# STACK_TOP - 16 (five arguments, cs, return address, pushed bp)
	if not diffs.is_empty() and _sim.wheels.passes == 5 and _vm.mem[BtoVm.STACK_TOP - 18] == 5:
		_undefined += 1
		diffs.clear()
	if not diffs.is_empty():
		_bad += 1
		for d in diffs:
			var key := d.split(":")[0].split("[")[0]
			_fields_bad[key] = _fields_bad.get(key, 0) + 1
		if _bad <= _show:
			print("%s t%d (tick %d): %s" % [_context, _local, _tick, "; ".join(diffs)])
		if OS.get_environment("TRACE") != "" and not _traced:
			_traced = true
			var names := PackedStringArray()
			for pc in _vm.trace:
				if BtoData.UPS_LABELS.has(pc):
					names.append(str(BtoData.UPS_LABELS[pc]).replace("loc_", ""))
			print("  path: " + " ".join(names))
			print("  pre: %s" % str(_pre))
			print("  port ip %s fall %s" % [str(_sim.wheels._ip), str(_sim.wheel_fall)])
			for w in _vm.watch_log:
				print("  watch %s: %s" % [BtoData.UPS_LABELS[w[0]], str(w.slice(1))])


## A heading as the 16 bit word the original keeps (0..0x3FF).
func _wrap(v: int) -> int:
	return v & 0x3FF


func _check(diffs: PackedStringArray, name: String, asm, port) -> void:
	if name == "rot":
		asm = Vector3i(asm.x & 0x3FF, asm.y, asm.z)
	if asm != port:
		diffs.append("%s: asm %s port %s" % [name, str(asm), str(port)])
