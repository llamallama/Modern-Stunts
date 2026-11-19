extends HeadlessTool
## Runs the original's opponent_op (seg001.asm, translated by tools/gen_bto.py with update_car_speed,
## update_grip, car_car_speed_adjust_maybe and update_player_state, run in BtoVm) next to
## CarSim.opponent_op and compares the opponent after every tick: position, angles, engine and
## gearbox, steering and grip, wheels and suspension, surfaces, its guide point and the points beside
## it, route index, laps, target speed, "Opponent Near" (field_45E), field_C8 of both cars, what a
## collision did to the player, and the update_crash_state calls. Each tick starts both from the
## port's state just before opponent_op (Race.opponent_hook), so a difference does not carry over.
## Drives, for every driver: the player chasing the opponent (contacts, "Opponent Near") and the
## player standing at the start while the opponent races its laps (finish).
## Env: STUNTS_DIR (trailing slash), TRACK (file in tracks/, default DEFAULT.TRK), MODE=chase or alone
## (default both), FROM=N (compare from tick N of each drive on; before it only the port runs, much
## faster), OPP=1,2 drivers (default all), TICKS per drive (default 3000), SHOW=N differences printed
## (default 10), FPS=10 (the race's framespersec, default 20), DEBUG_AT="opp 1 alone t1338": for that
## tick, the original's path through update_player_state, its wheel positions and plane data at each
## height check (loc_15257), and the port's wheel debug lines.
## MODE=intro: instead, the 3D intro's drive (IntroDrive) on TRACK for TICKS ticks, compared the same way.
## RPL=FILE (a path, or a name in the game folder): instead, a replay file's drive (its track, car, tick rate
## and inputs) with the player's part of player_op before update_player_state compared each tick: the
## original's update_car_speed, upd_statef20_from_steer_input and update_grip from the port's state just
## before CarSim._update_speed (CarSim.tick_hook -1) against CarSim after _update_grip (hook 0): engine,
## gearbox, speed, steering and grip. FROM, SHOW and DEBUG_AT as above (DEBUG_AT="rpl t340").
## Exit code 1 on any difference.

var _vm: BtoVm
var _race: Race
var _map: TrackMap
var _f: Dictionary
var _pre := {}
var _compared := 0
var _bad := 0
var _show := 10
var _fields_bad := {}
var _seen := {"near 1": 0, "near 2": 0, "contact": 0, "car crash": 0, "finish": 0, "new piece": 0, "lap": 0, "braking": 0, "shift": 0}
var _context := ""
## Ticks ending in the "5 passes" crash: the original then runs carState_rc_op with wheel words it did
## not set this tick (stack leftovers), so suspension and pose after it are not defined by the routine
## alone; not compared, as in test_physics_diff.gd.
var _undefined := 0
var _tick := 0
## What _hook compares: the opponent, the player, their RaceState and gameconfig.game_opponenttype.
var _opp_car: CarSim
var _player_car: CarSim
var _rstate: RaceState
var _opp_number := 0


func _init() -> void:
	var dir := OS.get_environment("STUNTS_DIR")
	if OS.get_environment("SHOW") != "":
		_show = int(OS.get_environment("SHOW"))
	_f = BtoData.STRUCTS["CARSTATE"]
	var pre := ResFile.load_file(dir + "GAME.PRE")
	if pre == null:
		print("no GAME.PRE in STUNTS_DIR")
		finish(2)
		return
	if OS.get_environment("RPL") != "":
		_run_rpl(dir)
		return
	var ticks := 3000 if OS.get_environment("TICKS") == "" else int(OS.get_environment("TICKS"))
	if OS.get_environment("MODE") == "intro":
		_run_intro(dir, ticks)
		return
	var car := CarData.load_car(dir, "COUN")
	var simd := _simd_chunk(dir + "CARCOUN.RES")
	if simd.is_empty():
		return
	var track := _load_track(dir)
	if track == null:
		print("cannot read the track")
		finish(2)
		return
	var drivers := OpponentData.numbers(dir)
	if OS.get_environment("OPP") != "":
		drivers = PackedInt32Array()
		for t in OS.get_environment("OPP").split(","):
			drivers.append(int(t))
	for n in drivers:
		var driver := OpponentData.load_driver(dir, n)
		for mode in (["chase", "alone"] if OS.get_environment("MODE") == "" else [OS.get_environment("MODE")]):
			_map = TrackMap.create(track, pre.chunks["wall"], pre.chunks["plan"])
			_vm = _map.vm
			_race = Race.new(_map, car, driver, car)
			if OS.get_environment("FPS") != "":
				_race.state.fps = int(OS.get_environment("FPS"))
			_load_simd("simd_player", "td04_aerotable_pl", simd, car)
			_load_simd("simd_opponent", "td05_aerotable_op", simd, car)
			_vm.set_var("framespersec", _race.state.fps)
			_vm.set_byte("is_in_replay", 1)  # skips the sound calls
			_vm.set_byte("game_replay_mode", 0)
			_race.opponent_hook = _hook
			_opp_car = _race.opponent
			_player_car = _race.player
			_rstate = _race.state
			_opp_number = _race.driver.number
			_start()
			var before := _bad
			var finished := false
			for t in ticks:
				_context = "opp %d %s t%d" % [n, mode, t]
				_tick = t
				_race.step(_chase() if mode == "chase" else (1 if t == 0 else 0))
				if _race.opponent.crash_state == 3 and not finished:
					finished = true
					_seen["finish"] += 1
				if _race.opponent.crash_state != 0 and _race.opponent.speed2 == 0 and _race.opponent.crash_state != 3:
					_start()
			print("driver %d (%s) %s: %d ticks differ, opponent %s, laps %d" % [n, driver.initials, mode, _bad - before, ["racing", "crashed", "sunk", "finished"][_race.opponent.crash_state], _race.opponent.guide.crossings])
	print("%d ticks compared, %d differ, not comparable: %d five-pass crash ticks; fields %s; cases %s" % [_compared, _bad, _undefined, str(_fields_bad), str(_seen)])
	var missing := []
	for k in _seen:
		if _seen[k] == 0:
			missing.append(k)
	if not missing.is_empty():
		print("cases that never came up: %s" % str(missing))
	finish(0 if _bad == 0 else 1)


## MODE=intro: the 3D intro's drive (IntroDrive: init_plantrak's loop, game_inputmode 2, no opponent
## type) on TRACK, compared each tick as the others.
func _run_intro(dir: String, ticks: int) -> void:
	var car := CarData.load_car(dir, "COUN")
	var simd := _simd_chunk(dir + "CARCOUN.RES")
	if simd.is_empty():
		return
	var pre := ResFile.load_file(dir + "GAME.PRE")
	var track := _load_track(dir)
	if track == null:
		print("cannot read the track")
		finish(2)
		return
	_map = TrackMap.create(track, pre.chunks["wall"], pre.chunks["plan"])
	_vm = _map.vm
	var drive := IntroDrive.new(_map, car)
	_load_simd("simd_player", "td04_aerotable_pl", simd, car)
	_load_simd("simd_opponent", "td05_aerotable_op", simd, car)
	_vm.set_var("framespersec", drive.state.fps)
	_vm.set_byte("is_in_replay", 1)
	_vm.set_byte("game_replay_mode", 0)
	_opp_car = drive.car
	_player_car = drive.player
	_rstate = drive.state
	_opp_number = 0
	for t in ticks:
		_context = "intro t%d" % t
		_tick = t
		_hook(0)
		drive.step()
		_hook(1)
	var at := drive.car_position()
	print("intro: %d ticks compared, %d differ; fields %s; car at %s heading %d, route %d, laps %d" % [_compared, _bad, str(_fields_bad), str(at), drive.car.heading_units, drive.car.guide.path_index, drive.car.guide.crossings])
	finish(0 if _bad == 0 else 1)


## The car file's simd chunk, or an empty one after finish(2) when it cannot be read.
func _simd_chunk(path: String) -> PackedByteArray:
	var res := ResFile.load_file(path)
	if res == null or not res.chunks.has("simd"):
		print("no simd in ", path)
		finish(2)
		return PackedByteArray()
	return res.chunks["simd"]


## TRACK, a file in tracks/, or the game's DEFAULT.TRK.
func _load_track(dir: String) -> Track:
	var track_name := OS.get_environment("TRACK")
	return Track.load_file(dir + "DEFAULT.TRK" if track_name == "" else ProjectSettings.globalize_path("res://../tracks/") + track_name)


## RPL: the replay's drive; _player_hook compares the player's speed, steering and grip each tick.
func _run_rpl(dir: String) -> void:
	var path := OS.get_environment("RPL")
	var r := ReplayFile.load_file(path if path.begins_with("/") else dir + path)
	if r == null:
		print("cannot read the replay ", path)
		finish(2)
		return
	var car_dir := StuntsData.car_dir(dir, r.player_car)
	var car := CarData.load_car(car_dir, r.player_car)
	var simd := _simd_chunk(car_dir.path_join("CAR%s.RES" % r.player_car))
	if simd.is_empty():
		return
	var pre := ResFile.load_file(dir + "GAME.PRE")
	var driver: OpponentData = null
	var opp_car: CarData = null
	if r.opponent != 0:
		driver = OpponentData.load_driver(dir, r.opponent)
		opp_car = CarData.load_car(StuntsData.car_dir(dir, r.opponent_car), r.opponent_car)
	_map = TrackMap.create(r.track, pre.chunks["wall"], pre.chunks["plan"])
	_vm = _map.vm
	_race = Race.new(_map, car, driver, opp_car)
	_race.state.fps = r.fps
	_race.state.replaying = true
	_race.rpl = r.inputs
	_race.player.automatic = r.player_transmission != 0
	_load_simd("simd_player", "td04_aerotable_pl", simd, car)
	_vm.set_var("framespersec", r.fps)
	_vm.set_var("steerWhlRespTable_ptr", BtoData.SYMBOLS["steerWhlRespTable_10fps" if r.fps == 10 else "steerWhlRespTable_20fps"])
	_vm.set_byte("is_in_replay", 1)  # skips the sound calls
	_vm.set_byte("game_replay_mode", 2)
	_vm.set_byte("gameconfig.game_opponenttype", r.opponent)
	_race.player.tick_hook = _player_hook
	_start()
	print("replay: car %s, opponent %d, track %s, %d fps, %d frames" % [r.player_car, r.opponent, r.track_name, r.fps, r.frames])
	for t in r.frames:
		_context = "rpl t%d" % t
		_tick = t
		_race.step_replay()
	var p := _race.player
	print("end: frame %d, crash %d %s, finish frame %d" % [_race.state.game_frame, p.crash_state, p.crash_why, p.finish_frame])
	print("%d ticks compared, %d differ; fields %s" % [_compared, _bad, str(_fields_bad)])
	finish(0 if _bad == 0 else 1)


## The fields of the player's CARSTATE that player_op's update_car_speed, upd_statef20_from_steer_input
## and update_grip change.
const HEAD_FIELDS := ["steer", "rpm", "last_rpm", "speed_diff", "speed", "speed2", "last_speed", "ratio", "ratio8",
	"knob", "knob_to", "angle36", "angle_z", "angle40", "demanded", "grip_sum", "braking", "accel", "gear",
	"limiter", "sliding", "changing", "timer"]


func _player_hook(stage: int) -> void:
	if _tick < int(OS.get_environment("FROM")):
		return
	var player := _race.player
	if stage == -1:
		_pre = {"player": _snap(player), "input": player.tick_input}
		return
	if stage != 0 or _pre.is_empty():
		return
	var base: int = BtoData.SYMBOLS["state.playerstate"]
	var simd: int = BtoData.SYMBOLS["simd_player"]
	_write(base, _pre.player)
	_w8(base, "car_transmission", 1 if player.automatic else 0)
	_vm.set_byte("state.game_inputmode", _race.state.input_mode)
	var input: int = _pre.input
	_vm._start("update_car_speed", [input, 0, base, simd])
	_vm._start("upd_statef20_from_steer_input", [(input >> 2) & 3])
	_vm._start("update_grip", [base, simd, 1])
	var asm := _read(base)
	var port := _snap(player)
	_compared += 1
	var diffs := PackedStringArray()
	for k in HEAD_FIELDS:
		if str(asm[k]) != str(port[k]):
			diffs.append("%s: asm %s port %s" % [k, str(asm[k]), str(port[k])])
	if OS.get_environment("DEBUG_AT") == _context:
		print("  pre: %s input %d" % [str(_pre.player), input])
		print("  asm: %s" % str(asm))
		print("  port: %s" % str(port))
	_pre = {}
	if not diffs.is_empty():
		_bad += 1
		for d in diffs:
			var key := d.split(":")[0]
			_fields_bad[key] = _fields_bad.get(key, 0) + 1
		if _bad <= _show:
			print("%s: %s" % [_context, "; ".join(diffs)])


## Both cars at the start line (init_game_state); the race starts at once.
func _start() -> void:
	var tile := _map.gate_tile()
	var angle := _vm.get_var("track_angle")
	var heading := angle * TAU / 1024.0
	var fwd := Vector3(sin(heading), 0.0, cos(heading))
	var left := Vector3(cos(heading), 0.0, -sin(heading))
	var center := Vector3((tile.x + 0.5) * 1024.0, 0.0, ((29 - tile.y) + 0.5) * 1024.0 - CarSim.Z_OFFSET)
	_race.start_waiting(center - fwd * 210.0 + left * 36.0, heading)


## The player steers at the opponent at full throttle, braking when close and fast.
func _chase() -> int:
	var p := _race.player
	var o := _race.opponent
	var d := (o.wheels.body - p.wheels.body) / 64.0
	var to := atan2(d.x, d.z)
	var off := wrapf(to - p.heading_units * TAU / 1024.0, -PI, PI)
	var input := CarSim.INPUT_ACCELERATE
	if Vector2(d.x, d.z).length() < 300.0 and p.mph() > o.mph() + 10.0:
		input = CarSim.INPUT_BRAKE
	if off > 0.08:
		input |= CarSim.INPUT_STEER_RIGHT
	elif off < -0.08:
		input |= CarSim.INPUT_STEER_LEFT
	if p.crash_state != 0 and p.speed2 == 0:
		_start()
	return input


## The car's SIMD as the file has it, and its air resistance table where aerorestable points.
func _load_simd(simd_name: String, aero_table: String, simd: PackedByteArray, car: CarData) -> void:
	var at: int = BtoData.SYMBOLS[simd_name]
	var s: Dictionary = BtoData.STRUCTS["SIMD"]
	for i in mini(simd.size(), s["aerorestable"]):
		_vm.mem[at + i] = simd[i]
	var table: int = _vm._far[aero_table]
	for i in car.aero_table.size():
		_vm._w16(table + i * 2, car.aero_table[i])
	_vm._w16(at + s["aerorestable"], table - BtoVm.FAR_LINEAR)
	_vm._w16(at + s["aerorestable"] + 2, BtoVm.FAR_SEGMENT)


func _snap(c: CarSim) -> Dictionary:
	var w := c.wheels
	var g := c.guide
	return {
		"pos": Vector3i(floori(w.body.x), floori(w.body.y), floori(w.body.z)), "rot": Vector3i(-c.heading_units & 0x3FF, w.rot_x, w.rot_z),
		"gravity": c.pseudo_gravity, "steer": c.steering_angle, "rpm": c.currpm, "last_rpm": c.last_rpm, "speed_diff": c.speed_diff,
		"speed": c.speed, "speed2": c.speed2, "last_speed": c.last_speed, "ratio": c.gear_ratio, "ratio8": c.gear_ratio_shr8,
		"knob": c.knob, "knob_to": c.knob_target, "angle36": c.wheel_angle36, "angle_z": c.angle_z, "angle40": c.front_wheel_angle,
		"demanded": c.demanded_grip, "grip_sum": c.grip_sum, "dir48": g.direction, "route": g.path_index,
		"rc1": c.wheel_fall.duplicate(), "rc2": w.rc2.duplicate(), "rc4": w.rc4.duplicate(), "rc5": w.rc5.duplicate(),
		"whl1": _vecs(w.whl1), "whl2": _vecs(w.whl2), "point": g.point, "left": g.left, "right": g.right, "b6": g.field_b6,
		"braking": c.is_braking, "accel": c.is_accelerating, "gear": c.current_gear, "surf": c.surface_whl.duplicate(),
		"limiter": c.engine_limiter_timer, "sliding": c.sliding, "c8": c.touching, "crash": c.crash_state, "changing": c.changing_gear,
		"timer": c.gear_timer, "laps": g.crossings, "step": g.point_step, "cf": c.skid, "on_ground": c.on_ground,
	}


static func _vecs(a: Array) -> Array:
	var out := []
	for v in a:
		out.append(Vector3i(v))
	return out


func _w16(base: int, field: String, v: int, offset := 0) -> void:
	_vm._w16(base + _f[field] + offset, v)


func _w8(base: int, field: String, v: int, offset := 0) -> void:
	_vm.mem[base + _f[field] + offset] = v & 0xFF


func _r16(base: int, field: String, offset := 0) -> int:
	return _vm._r16s(base + _f[field] + offset)


func _r8(base: int, field: String, offset := 0) -> int:
	return _vm.mem[base + _f[field] + offset]


## The port's car into a CARSTATE of the data segment.
func _write(base: int, p: Dictionary) -> void:
	for i in 3:
		var v: int = p.pos[i]
		_w16(base, "car_posWorld1", v & 0xFFFF, i * 4)
		_w16(base, "car_posWorld1", (v >> 16) & 0xFFFF, i * 4 + 2)
	var rot: Vector3i = p.rot
	_w16(base, "car_rotate", rot.x)
	_w16(base, "car_rotate", rot.y, 2)
	_w16(base, "car_rotate", rot.z, 4)
	_w16(base, "car_pseudoGravity", p.gravity)
	_w16(base, "car_steeringAngle", p.steer)
	_w16(base, "car_currpm", p.rpm)
	_w16(base, "car_lastrpm", p.last_rpm)
	_w16(base, "car_speeddiff", p.speed_diff)
	_w16(base, "car_speed", p.speed)
	_w16(base, "car_speed2", p.speed2)
	_w16(base, "car_lastspeed", p.last_speed)
	_w16(base, "car_gearratio", p.ratio)
	_w16(base, "car_gearratioshr8", p.ratio8)
	_w16(base, "car_knob_x", p.knob.x)
	_w16(base, "car_knob_y", p.knob.y)
	_w16(base, "car_knob_x2", p.knob_to.x)
	_w16(base, "car_knob_y2", p.knob_to.y)
	_w16(base, "car_36MwhlAngle", p.angle36)
	_w16(base, "car_angle_z", p.angle_z)
	_w16(base, "car_40MfrontWhlAngle", p.angle40)
	_w16(base, "field_42", 0)
	_w16(base, "car_demandedGrip", p.demanded)
	_w16(base, "car_surfacegrip_sum", p.grip_sum)
	_w16(base, "field_48", p.dir48)
	_w16(base, "car_trackdata3_index", p.route)
	var front := 0
	var rear := 0
	for i in 4:
		_w16(base, "car_rc1", p.rc1[i], i * 2)
		_w16(base, "car_rc2", p.rc2[i], i * 2)
		_w16(base, "car_rc3", 0, i * 2)
		_w16(base, "car_rc4", p.rc4[i], i * 2)
		_w16(base, "car_rc5", p.rc5[i], i * 2)
		for k in 3:
			_w16(base, "car_whlWorldCrds1", p.whl1[i][k], i * 6 + k * 2)
			_w16(base, "car_whlWorldCrds2", p.whl2[i][k], i * 6 + k * 2)
		_w8(base, "car_surfaceWhl", p.surf[i], i)
		if i < 2:
			front += p.surf[i]
		else:
			rear += p.surf[i]
	for k in 3:
		_w16(base, "car_vec_unk3", p.point[k], k * 2)
		_w16(base, "car_vec_unk4", p.left[k], k * 2)
		_w16(base, "car_vec_unk5", p.right[k], k * 2)
	_w16(base, "field_B6", p.b6)
	_w8(base, "car_is_braking", 1 if p.braking else 0)
	_w8(base, "car_is_accelerating", 1 if p.accel else 0)
	_w8(base, "car_current_gear", p.gear)
	_w8(base, "car_sumSurfFrontWheels", front)
	_w8(base, "car_sumSurfRearWheels", rear)
	_w8(base, "car_sumSurfAllWheels", (front + rear) if p.on_ground else 0)
	_w8(base, "car_engineLimiterTimer", p.limiter)
	_w8(base, "car_slidingFlag", 1 if p.sliding else 0)
	_w8(base, "field_C8", 1 if p.c8 else 0)
	_w8(base, "car_crashBmpFlag", p.crash)
	_w8(base, "car_changing_gear", 1 if p.changing else 0)
	_w8(base, "car_fpsmul2", p.timer)
	_w8(base, "car_transmission", 1)
	_w8(base, "field_CD", p.laps)
	_w8(base, "field_CE", p.step)
	_w8(base, "field_CF", p.cf)


## A CARSTATE of the data segment in _snap's form (the fields opponent_op can change).
func _read(base: int) -> Dictionary:
	var out := {}
	var pos := Vector3i.ZERO
	for i in 3:
		pos[i] = _vm._r32s(base + _f["car_posWorld1"] + i * 4)
	out.pos = pos
	out.rot = Vector3i(_r16(base, "car_rotate") & 0x3FF, _r16(base, "car_rotate", 2), _r16(base, "car_rotate", 4))
	out.gravity = _r16(base, "car_pseudoGravity")
	out.steer = _r16(base, "car_steeringAngle")
	out.rpm = _r16(base, "car_currpm") & 0xFFFF
	out.last_rpm = _r16(base, "car_lastrpm") & 0xFFFF
	out.speed_diff = _r16(base, "car_speeddiff")
	out.speed = _r16(base, "car_speed") & 0xFFFF
	out.speed2 = _r16(base, "car_speed2") & 0xFFFF
	out.last_speed = _r16(base, "car_lastspeed") & 0xFFFF
	out.ratio = _r16(base, "car_gearratio") & 0xFFFF
	out.ratio8 = _r16(base, "car_gearratioshr8")
	out.knob = Vector2i(_r16(base, "car_knob_x"), _r16(base, "car_knob_y"))
	out.knob_to = Vector2i(_r16(base, "car_knob_x2"), _r16(base, "car_knob_y2"))
	out.angle36 = _r16(base, "car_36MwhlAngle")
	out.angle_z = _r16(base, "car_angle_z")
	out.angle40 = _r16(base, "car_40MfrontWhlAngle")
	out.demanded = _r16(base, "car_demandedGrip")
	out.grip_sum = _r16(base, "car_surfacegrip_sum")
	out.dir48 = _r16(base, "field_48")
	out.route = _r16(base, "car_trackdata3_index")
	for k in ["rc1", "rc2", "rc4", "rc5"]:
		var a := []
		for i in 4:
			a.append(_r16(base, "car_" + k, i * 2))
		out[k] = a
	for k in ["whl1", "whl2"]:
		var a := []
		for i in 4:
			var f := "car_whlWorldCrds1" if k == "whl1" else "car_whlWorldCrds2"
			a.append(Vector3i(_r16(base, f, i * 6), _r16(base, f, i * 6 + 2), _r16(base, f, i * 6 + 4)))
		out[k] = a
	out.point = Vector3i(_r16(base, "car_vec_unk3"), _r16(base, "car_vec_unk3", 2), _r16(base, "car_vec_unk3", 4))
	out.left = Vector3i(_r16(base, "car_vec_unk4"), _r16(base, "car_vec_unk4", 2), _r16(base, "car_vec_unk4", 4))
	out.right = Vector3i(_r16(base, "car_vec_unk5"), _r16(base, "car_vec_unk5", 2), _r16(base, "car_vec_unk5", 4))
	out.b6 = _r16(base, "field_B6")
	out.braking = _r8(base, "car_is_braking") != 0
	out.accel = _r8(base, "car_is_accelerating") != 0
	out.gear = _r8(base, "car_current_gear")
	var surf := []
	for i in 4:
		surf.append(_r8(base, "car_surfaceWhl", i))
	out.surf = surf
	out.limiter = _r8(base, "car_engineLimiterTimer")
	out.sliding = _r8(base, "car_slidingFlag") != 0
	out.c8 = _r8(base, "field_C8") != 0
	out.crash = _r8(base, "car_crashBmpFlag")
	out.changing = _r8(base, "car_changing_gear") != 0
	out.timer = _r8(base, "car_fpsmul2")
	out.laps = _r8(base, "field_CD")
	out.step = _r8(base, "field_CE")
	out.cf = _r8(base, "field_CF")
	return out


func _hook(stage: int) -> void:
	var opp := _opp_car
	var player := _player_car
	var debug := OS.get_environment("DEBUG_AT") == _context
	if _tick < int(OS.get_environment("FROM")):  # an empty FROM is 0
		return
	if stage == 0:
		opp.wheels.debug = debug
		_pre = {"opp": _snap(opp), "player": _snap(player), "speed": opp.guide.target_speed, "crash_p": player.crash_state}
		return
	var base_o: int = BtoData.SYMBOLS["state.opponentstate"]
	var base_p: int = BtoData.SYMBOLS["state.playerstate"]
	_write(base_o, _pre.opp)
	_write(base_p, _pre.player)
	_vm.set_byte("state.field_3F9", _pre.speed)
	_vm.set_byte("state.field_45E", 0xFF)
	_vm.set_byte("state.game_inputmode", _rstate.input_mode)
	_vm.set_byte("gameconfig.game_opponenttype", _opp_number)
	var signs: int = BtoData.SYMBOLS["state.field_3FA"]
	for i in _rstate.signs_hit.size():
		_vm.mem[signs + i] = 1 if _rstate.signs_hit[i] else 0
	_vm.tracing = debug
	_vm.trace.clear()
	_vm.watch_log.clear()
	if debug:
		for pc in BtoData.UPS_LABELS:
			if BtoData.UPS_LABELS[pc] == "loc_15257":
				_vm.watches[pc] = [-454, -452, -450, "planindex", "terrainHeight", "elem_xCenter", "elem_zCenter", "byte_4392C"]
	_vm.run_opponent_op()
	_vm.tracing = false
	opp.wheels.debug = false
	if debug:
		var names := PackedStringArray()
		for pc in _vm.trace:
			if BtoData.UPS_LABELS.has(pc):
				names.append(str(BtoData.UPS_LABELS[pc]).replace("loc_", ""))
		print("  asm path: " + " ".join(names))
		print("  pre: %s" % str(_pre.opp))
		for w in _vm.watch_log:
			print("  watch 15257 (vec_1C6, plane, terrain, centre x z, low): %s" % str(w.slice(1)))
	_compared += 1
	var asm := _read(base_o)
	var port := _snap(opp)
	port.erase("on_ground")
	var asm_p := _read(base_p)
	var port_p := _snap(player)
	# update_crash_state is a stub in BtoVm that only logs (kind, MplayerFlag): apply the first call
	# per car that has not crashed yet as the routine would (crashBmpFlag; kinds 2 and 5 stop the car)
	var calls := []
	for i in _vm.crash_calls.size():
		calls.append([_vm.crash_calls[i], _vm.crash_flags[i]])
	var applied := {}
	for c in calls:
		var car_state: Dictionary = asm if c[1] == 1 else asm_p
		var was: int = _pre.opp.crash if c[1] == 1 else _pre.crash_p
		if was != 0 or applied.has(c[1]):
			continue
		applied[c[1]] = true
		car_state.crash = {1: 1, 5: 1, 2: 2, 3: 3}.get(c[0], car_state.crash)
		if c[0] == 2 or c[0] == 5:
			car_state.speed = 0
			car_state.speed2 = 0
	var diffs := PackedStringArray()
	for k in port:
		if str(asm[k]) != str(port[k]):
			diffs.append("%s: asm %s port %s" % [k, str(asm[k]), str(port[k])])
	for k in ["speed", "speed2", "angle36", "c8", "crash"]:
		if str(asm_p[k]) != str(port_p[k]):
			diffs.append("player %s: asm %s port %s" % [k, str(asm_p[k]), str(port_p[k])])
	if _vm.get_byte("state.field_3F9") != opp.guide.target_speed:
		diffs.append("field_3F9: asm %d port %d" % [_vm.get_byte("state.field_3F9"), opp.guide.target_speed])
	if _vm.get_byte("state.field_45E") != _rstate.opponent_near:
		diffs.append("field_45E: asm %d port %d" % [_vm.get_byte("state.field_45E"), _rstate.opponent_near])
	_count_cases(port)
	if not diffs.is_empty() and opp.wheels.passes == 5 and calls.has([1, 1]):
		_undefined += 1
		diffs.clear()
	if not diffs.is_empty():
		_bad += 1
		for d in diffs:
			var key := d.split(":")[0]
			_fields_bad[key] = _fields_bad.get(key, 0) + 1
		if _bad <= _show:
			print("%s: %s" % [_context, "; ".join(diffs)])


func _count_cases(port: Dictionary) -> void:
	var near := _rstate.opponent_near
	if near == 1:
		_seen["near 1"] += 1
	elif near == 2:
		_seen["near 2"] += 1
	if port.c8 and not _pre.opp.c8:
		_seen["contact"] += 1
	if _pre.opp.crash == 0 and port.crash == 1 and _opp_car.crash_why == "car":
		_seen["car crash"] += 1
	if port.route != _pre.opp.route:
		_seen["new piece"] += 1
	if port.laps != _pre.opp.laps:
		_seen["lap"] += 1
	if port.braking:
		_seen["braking"] += 1
	if port.changing and not _pre.opp.changing:
		_seen["shift"] += 1
