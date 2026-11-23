extends HeadlessTool
## TrackGuide.tail against player_op's tail (seg001, from `mov al,
## state.field_45B`) in BtoVm, each tick from the port's state.

var _vm: BtoVm
var _race: Race
var _sim: CarSim
var _pre := {}
var _compared := 0
var _bad := 0
var _show := 10
var _fields_bad := {}
## How often each case came up; the test is only as good as this.
var _seen := {"arrow left": 0, "arrow right": 0, "wrong way": 0, "penalty": 0, "show penalty": 0, "crossing": 0, "finish": 0, "45b=1": 0, "45b=2": 0, "no path": 0}


func _init() -> void:
	var dir := OS.get_environment("STUNTS_DIR")
	if OS.get_environment("SHOW") != "":
		_show = int(OS.get_environment("SHOW"))
	var randoms := 40 if OS.get_environment("RANDOM") == "" else int(OS.get_environment("RANDOM"))
	var car := CarData.load_car(dir, "COUN")
	var track_name := OS.get_environment("TRACK")
	var track := Track.load_file(dir + "DEFAULT.TRK" if track_name == "" else ProjectSettings.globalize_path("res://../tracks/") + track_name)
	var pre := ResFile.load_file(dir + "GAME.PRE")
	if pre == null:
		print("no GAME.PRE in STUNTS_DIR")
		finish(2)
		return
	if track == null:
		print("cannot read the track")
		finish(2)
		return
	var map := TrackMap.create(track, pre.chunks["wall"], pre.chunks["plan"])
	_vm = map.vm
	_vm.set_var("framespersec", CarSim.TICKS_PER_SECOND)
	var start := Vector3.ZERO
	var heading := 0.0
	for r in Track.SIZE:
		for c in Track.SIZE:
			var item := map.item_at(c, r)
			if TrackMap.START_ELEMENTS.has(item):
				start = Vector3((c + 0.5) * 1024.0, 0.0, (r + 0.5) * 1024.0 - CarSim.Z_OFFSET)
				heading = int(TrackMap.START_ELEMENTS[item]) * TAU / 1024.0
	# 1: the scripted drive of the other differential tests
	_begin(car, map, start, heading)
	for part in [[200, 1], [60, 1 | 4], [100, 1], [80, 1 | 8], [150, 1], [100, 2], [80, 0]]:
		for t in part[0]:
			_step(part[1])
	print("scripted: %d compared, %d differ" % [_compared, _bad])
	# 2 and 3: the autopilot, forwards and from the start heading reversed
	for back in [false, true]:
		_begin(car, map, start, heading + (PI if back else 0.0))
		var finished := 0
		for t in 6000:
			if _sim.crash_state != 0:
				if _sim.crash_state == 3:
					finished += 1
				elif OS.get_environment("DEBUG") != "":
					print("crash at tick %d piece %d %s mph %.0f" % [t, _sim.guide.piece_now, _sim.crash_why, _sim.mph()])
				_begin(car, map, start, heading + (PI if back else 0.0))
			_step(_autopilot(back, t))
			if OS.get_environment("DEBUG") != "" and t % 250 == 0:
				print("t %d piece %d mph %.0f dir %d 45b %d crossings %d" % [t, _sim.guide.piece_now, _sim.mph(), _sim.guide.direction, _sim.guide.state45b, _sim.guide.crossings])
		print("autopilot%s: %d compared, %d differ, %d finishes" % [" reversed" if back else "", _compared, _bad, finished])
	# 4: random inputs from random headings around the start line
	var rng := RandomNumberGenerator.new()
	rng.seed = 12345
	for n in randoms:
		_begin(car, map, start + Vector3(rng.randi_range(-300, 300), 0, rng.randi_range(-300, 300)), rng.randf() * TAU)
		var input := 1
		for t in 1500:
			if t % 20 == 0:
				input = [1, 1, 1 | 4, 1 | 8, 1, 2, 0, 1 | 4, 1 | 8][rng.randi_range(0, 8)]
			_step(input)
			if _sim.crash_state != 0 and _sim.speed == 0:
				break
	print("random: %d compared, %d differ" % [_compared, _bad])
	print("%d ticks compared, %d differ; fields %s; cases %s" % [_compared, _bad, str(_fields_bad), str(_seen)])
	var missing := _seen.keys().filter(func(k): return _seen[k] == 0)
	if not missing.is_empty():
		print("NOT COVERED: %s" % str(missing))
	# every case comes up on DEFAULT.TRK; other tracks only report a missing one
	var covered := missing.is_empty() or track_name != ""
	finish(0 if _bad == 0 and covered and _compared > 0 else 1)


func _step(input: int) -> void:
	_race.step(input)
	_process_compare()


func _begin(car: CarData, map: TrackMap, pos: Vector3, heading: float) -> void:
	_race = Race.new(map, car)
	_sim = _race.player
	_race.place(pos, heading)
	_sim.tick_hook = _hook


## Steers at the tile two path pieces ahead under 55 mph; `back` turns away now
## and then, so the wrong way and going-back cases come up.
func _autopilot(back: bool, t: int) -> int:
	var piece := _sim.guide.piece_now
	for i in 2:
		var next := _vm.path_link("td01_track_file_cpy", piece)
		if next >= 0:
			piece = next
	var target := Vector3i(_vm.table_s16("trackcenterpos2", _vm.far_byte("td21_col_from_path", piece)), 0,
		_vm.table_s16("trackcenterpos", _vm.far_byte("td22_row_from_path", piece)))
	var body := _sim.wheels.body
	var d := target - Vector3i(floori(body.x) >> 6, 0, floori(body.z) >> 6)
	var v := Mat14.mul_vector(d, Mat14.rot_zxy(_sim.wheels.rot_z, _sim.wheels.rot_x, -_sim.heading_units, 1))
	var off := (((BtoVm.polar_angle(-v.x, v.z) & 0x3FF) + 0x200) & 0x3FF) - 0x200  # positive: to the left
	if back and t % 400 < 60:
		off = -off
	var input := 1 if _sim.mph() < 55 else 0
	if off > 12:
		input |= 8
	elif off < -12:
		input |= 4
	if absi(off) > 0x80 and _sim.mph() > 40:
		input = (input & ~1) | 2
	return input


func _guide_state() -> Dictionary:
	var g := _sim.guide
	return {
		"piece_now": g.piece_now, "piece_prev": g.piece_prev, "45b": g.state45b, "45c": g.state45c, "45d": g.state45d,
		"path_index": g.path_index, "point": g.point, "point_step": g.point_step, "crossings": g.crossings,
		"direction": g.direction, "b6": g.field_b6, "penalty": g.penalty, "penalty_time": g.penalty_time,
		"show_penalty": g.show_penalty, "crash": _sim.crash_state, "tile": _tile(),
	}


## The car's tile as detect_penalty keeps it; TrackGuide uses these in the VM's
## memory too, so the original's run is undone before the port's.
const TILE_VARS := ["state.game_startcol", "state.game_startcol2", "state.game_startrow", "state.game_startrow2"]


func _tile() -> Array:
	return TILE_VARS.map(func(n): return _vm.get_var(n))


func _set_tile(values: Array) -> void:
	for i in TILE_VARS.size():
		_vm.set_var(TILE_VARS[i], values[i])


func _hook(stage: int) -> void:
	if stage != 2:
		return
	# just before TrackGuide.tail: run the original's tail, then wait for ours
	_pre = _guide_state()
	var p := _pre
	var b := _sim.wheels.body
	_vm.set_dword("state.playerstate.car_posWorld1.lx", floori(b.x))
	_vm.set_dword("state.playerstate.car_posWorld1.ly", floori(b.y))
	_vm.set_dword("state.playerstate.car_posWorld1.lz", floori(b.z))
	_vm.set_var_at("state.playerstate.car_rotate", 0, -_sim.heading_units)
	_vm.set_var_at("state.playerstate.car_rotate", 2, _sim.wheels.rot_x)
	_vm.set_var_at("state.playerstate.car_rotate", 4, _sim.wheels.rot_z)
	_vm.set_byte("state.playerstate.car_crashBmpFlag", p.crash)
	_vm.set_var("state.playerstate.car_trackdata3_index", p.path_index)
	_vm.set_var_at("state.playerstate.car_vec_unk3", 0, p.point.x)
	_vm.set_var_at("state.playerstate.car_vec_unk3", 2, p.point.y)
	_vm.set_var_at("state.playerstate.car_vec_unk3", 4, p.point.z)
	_vm.set_byte("state.playerstate.field_CE", p.point_step)
	_vm.set_byte("state.playerstate.field_CD", p.crossings)
	_vm.set_var("state.playerstate.field_48", p.direction)
	_vm.set_var("state.playerstate.field_B6", p.b6)
	_vm.set_byte("state.field_45B", p["45b"])
	_vm.set_byte("state.field_45C", p["45c"])
	_vm.set_byte("state.field_45D", p["45d"])
	_vm.set_var("state.field_2F2", p.piece_now)
	_vm.set_var("state.field_2F4", p.piece_prev)
	_vm.set_var("state.game_penalty", p.penalty)
	_vm.set_var("penalty_time", p.penalty_time)
	_vm.set_byte("show_penalty_counter", p.show_penalty)
	_vm.run_player_op_tail()
	var asm := {
		"piece_now": _vm.get_var("state.field_2F2"), "piece_prev": _vm.get_var("state.field_2F4"),
		"45b": _vm.get_byte("state.field_45B"), "45c": _vm.get_byte("state.field_45C"), "45d": _vm.get_byte("state.field_45D"),
		"path_index": _vm.get_var("state.playerstate.car_trackdata3_index"),
		"point": Vector3i(_vm.get_var_at("state.playerstate.car_vec_unk3", 0), _vm.get_var_at("state.playerstate.car_vec_unk3", 2), _vm.get_var_at("state.playerstate.car_vec_unk3", 4)),
		"point_step": _vm.get_byte("state.playerstate.field_CE"), "crossings": _vm.get_byte("state.playerstate.field_CD"),
		"direction": _vm.get_var("state.playerstate.field_48"), "b6": _vm.get_var("state.playerstate.field_B6"),
		"penalty": _vm.get_var("state.game_penalty"), "penalty_time": _vm.get_var("penalty_time"),
		"show_penalty": _vm.get_byte("show_penalty_counter"),
		"crash": 3 if _vm.crash_calls.has(3) and p.crash == 0 else p.crash,  # update_crash_state leaves a crashed car
		"tile": _tile(),
	}
	_set_tile(p.tile)
	_compare_later = asm  # TrackGuide.tail runs next; _step compares after it


var _compare_later := {}


func _process_compare() -> void:
	if _compare_later.is_empty():
		return
	var asm := _compare_later
	_compare_later = {}
	var port := _guide_state()
	_compared += 1
	var diffs := []
	for k in asm:
		if asm[k] != port[k]:
			diffs.append(k)
			_fields_bad[k] = _fields_bad.get(k, 0) + 1
	if not diffs.is_empty():
		_bad += 1
		if _bad <= _show:
			print("tick %d (frame %d): %s\n  before %s\n  asm    %s\n  port   %s" % [_compared, _sim.state.game_frame, str(diffs), str(_pre), str(asm), str(port)])
	if port["45d"] == 1: _seen["arrow left"] += 1
	if port["45d"] == 2: _seen["arrow right"] += 1
	if port["45d"] == 3: _seen["wrong way"] += 1
	if port.penalty != _pre.penalty: _seen["penalty"] += 1
	if port.show_penalty > 0: _seen["show penalty"] += 1
	if port.crossings != _pre.crossings: _seen["crossing"] += 1
	if port.crash == 3 and _pre.crash != 3: _seen["finish"] += 1
	if port["45b"] == 1: _seen["45b=1"] += 1
	if port["45b"] == 2: _seen["45b=2"] += 1
	if port.path_index == TrackGuide.NONE: _seen["no path"] += 1
