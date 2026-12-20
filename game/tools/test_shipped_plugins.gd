extends "res://tools/plugin_test_base.gd"
## Switches each of the game's own plugins off, on and off, then runs the
## cases that need one; once off, nothing may name or reach a plugin.
## ONLY_PLUGINS (ids, comma separated) limits both to those plugins.

var _only := OS.get_environment("ONLY_PLUGINS").split(",", false)


func _init() -> void:
	_run.call_deferred()


func _run() -> void:
	_make_game()
	var game_dir := OS.get_environment("STUNTS_DIR")
	var has_folder := FileAccess.file_exists(game_dir.path_join("GAME1.P3S"))
	if has_folder:
		_open_game_folder(game_dir)
	_host.discover(PackedStringArray())
	_host.load_enabled()
	if _host.found.is_empty():
		print("no plugins found")
		finish(2)
		return
	for info in _host.found:
		if not _wanted([info.id]):
			continue
		if info.plugin != null:
			_check_on(info, "loaded at launch")
			await _off(info)
		await _host.switch(info, true)
		if info.plugin == null or not info.failed.is_empty():
			print("%s: does not load (%s)" % [info.id, info.failed if info.failed != "" else info.skipped])
			finish(2)
			return
		_check_on(info, "switched on")
		await _off(info)
	if has_folder:
		_close_game_folder()
	var checked := _host.found.filter(func(info: PluginInfo) -> bool: return _wanted([info.id]))
	print("%d plugins, %d leftovers" % [checked.size(), _bad])
	if _wanted(["respawner"]):
		await _check_respawner()
	if _wanted(["path_indicator", "minimap"]):
		await _check_lost_rules()
	if _wanted(["boost"]):
		_check_boost_once()
	if _wanted(["reverse"]):
		await _check_reverse()
	if _wanted(["analog_controls"]):
		_check_steer_step()
	if _wanted(["quiet_intro"]):
		_check_song_files()
	if _wanted(["chase_cam"]):
		await _check_stand_ins()
	if _wanted(["shadows"]):
		await _check_shadow_overlay()
	finish(1 if _bad else 0)


## True without ONLY_PLUGINS, else when it names every one of `ids`.
func _wanted(ids: Array) -> bool:
	return _only.is_empty() or ids.all(func(id: String) -> bool: return id in _only)


## A race on DEFAULT.TRK with the switched-on plugins' race code.
func _plugin_race(opponent := false) -> Race:
	return _default_race(opponent, _host.sim.for_race())


## The respawner's SimApi for `race`.
static func _respawner_sim(race: Race) -> StuntsPlugin.SimApi:
	return race.plugins._sim_of("respawner")


## The respawner's point for trail entry `entry` in `race`.
static func _point(plugin: Object, race: Race, entry: Dictionary) -> Dictionary:
	var sim := _respawner_sim(race)
	return plugin.call("point_of", sim, sim.path(), entry)


static func _flat(a: Vector3, b: Vector3) -> float:
	return Vector2(a.x - b.x, a.z - b.z).length()


## The respawner plugin on DEFAULT.TRK: one player keeps the original's crash
## by default; respawns face along the road and never add up; another car on
## a point sends the car to an older one; a blocked press lapses.
func _check_respawner() -> void:
	var info := _found("respawner")
	if info == null or _default_race() == null:
		_expect(false, "respawner: no plugin, or no DEFAULT.TRK in STUNTS_DIR")
		return
	await _host.switch(info, true)
	var plugin := info.plugin
	var race := _plugin_race()
	var car := race.player
	_expect(car.respawns, "respawner: a one-player race respawns after a crash")
	for t in 240:
		race.step(CarSim.INPUT_ACCELERATE)
	var own: Dictionary = car.data_of(info.id)
	var trail: Array = own["trail"]
	var n := trail.size()
	var bad := _respawn_misses(plugin, race)
	_expect(bad.is_empty(), "respawner: every point a respawn stands on is road (misses: %s)" % [bad])
	_check_respawn_pipe(plugin)
	var ahead: int = _point(plugin, race, {"piece": 1, "line": 1, "index": 0, "y": 0.0, "path": {}})["heading"]
	_expect(ahead == int(trail[0]["start"]["heading"]), "respawner: the start's next piece faces as the start does (%d)" % ahead)
	_check_respawn_rule(plugin)
	_expect(n >= 5, "respawner: %d pieces in the trail after 12 seconds" % n)
	var want: Vector3 = _point(plugin, race, trail[maxi(n - 4, 0)])["position"]
	var spots := []
	for crash in 2:
		car.crash(1)
		for t in 3 * race.state.fps + 2:
			race.step(0)
		spots.append([car.crash_state, _flat(car.position, want) < 16.0])
	_expect(spots == [[0, true], [0, true]], "respawner: two crashes in a row land on the same point: %s" % [spots])
	var bit := _game.input.plugin_bit("respawner.use")
	for t in 60:
		race.step(CarSim.INPUT_ACCELERATE)
	trail = own["trail"]
	var last: Vector3 = _point(plugin, race, trail[trail.size() - 1])["position"]
	race.step(0, 1 << bit)
	_expect(bit >= 0 and _flat(car.position, last) < 16.0 and car.crash_state == 0, "respawner: the button goes to the last piece reached")
	var two := _plugin_race(true)
	for t in 120:
		two.step(CarSim.INPUT_ACCELERATE)
	var points: Array = two.player.data_of(info.id)["trail"]
	var m := points.size()
	if m >= 2:
		two.opponent.crash(1)
		two.opponent.position = _point(plugin, two, points[m - 1])["position"]
		two.step(0, 1 << bit)
		var older: Vector3 = _point(plugin, two, points[m - 2])["position"]
		_expect(_flat(two.player.position, older) < 16.0, "respawner: a wreck on the last point sends the car one point back")
	else:
		_expect(false, "respawner: only %d trail pieces with an opponent" % m)
	var still := _plugin_race(true)
	var mine: Dictionary = still.player.data_of(info.id)
	var spot: Vector3 = _point(plugin, still, mine["trail"][0])["position"]
	var presses := []
	for t in still.state.fps + 2:
		still.opponent.position = spot
		still.step(0, (1 << bit) if t == 0 else 0)
		if t == 0 or t == still.state.fps - 1 or t == still.state.fps + 1:
			presses.append(mine["press"] >= 0)
	_expect(presses == [true, true, false], "respawner: a press on a point kept blocked lapses after 1 second: %s" % [presses])
	_check_respawn_computer(plugin)
	await _host.switch(info, false)


## The reverse plugin on DEFAULT.TRK: brake held at a stop shifts into reverse
## and backs up; accelerate at a stop shifts back into 1st and drives on.
func _check_reverse() -> void:
	var info := _found("reverse")
	if info == null or _default_race() == null:
		_expect(false, "reverse: no plugin, or no DEFAULT.TRK in STUNTS_DIR")
		return
	await _host.switch(info, true)
	var race := _plugin_race()
	var car := race.player
	var in_gear := func(gear: int) -> bool: return car.current_gear == gear and not car.changing_gear
	var got := [_step_until(race, CarSim.INPUT_BRAKE, in_gear.bind(0)), car.backwards]
	var back := _drive(race, CarSim.INPUT_BRAKE)
	got.append(car.speed > 0)
	got.append_array([_step_until(race, CarSim.INPUT_ACCELERATE, in_gear.bind(1)), not car.backwards])
	var ahead := _drive(race, CarSim.INPUT_ACCELERATE)
	got.append(back.length() > 0.0 and back.dot(ahead) < 0.0)
	_expect(got == [true, true, true, true, true, true],
		"reverse: brake shifts into reverse and backs up, accelerate drives on: %s" % [got])
	await _host.switch(info, false)


## Steps `race` with `input` until `done` is true, for at most 5 seconds.
static func _step_until(race: Race, input: int, done: Callable) -> bool:
	for t in race.state.fps * 5:
		if done.call():
			return true
		race.step(input)
	return done.call()


## The player's move along the ground in 2 seconds of `input`.
static func _drive(race: Race, input: int) -> Vector2:
	var start := race.player.position
	for t in race.state.fps * 2:
		race.step(input)
	var moved := race.player.position - start
	return Vector2(moved.x, moved.z)


## The computer driver keeps a trail, a crash puts it back, and it drives on
## from there on its route.
func _check_respawn_computer(plugin: Object) -> void:
	var race := _plugin_race(true)
	var cpu := race.opponent
	for t in 240:
		race.step(CarSim.INPUT_ACCELERATE)
	var trail: Array = cpu.data_of("respawner")["trail"]
	var n := trail.size()
	_expect(n >= 5, "respawner: the computer driver has %d pieces in its trail after 12 seconds" % n)
	if n < 5:
		return
	var entry: Dictionary = trail[n - 4]
	var want: Vector3 = _point(plugin, race, entry)["position"]
	cpu.crash(1)
	for t in 3 * race.state.fps + 2:
		race.step(CarSim.INPUT_ACCELERATE)
		if cpu.crash_state == 0:
			break
	var back := [cpu.crash_state, _flat(cpu.position, want) < 16.0, race.state.o_end_frame]
	_expect(back == [0, true, 0], "respawner: a crashed computer driver goes back 3 pieces: %s" % [back])
	var route: Array = entry["path"]["route"]
	var aim := cpu.guide_target()
	var last: bool = entry["index"] == race.map.guide_points(entry["line"]).size() - 1
	var ahead := [aim.get("piece"), aim.get("step")] == ([route[3], 0] if last else [entry["line"], entry["index"] + 1])
	var kept := [cpu.guide.path_index == route[0], aim.get("piece") == route[3], aim.get("step") == route[4], ahead]
	_expect(kept == [true, true, true, true], "respawner: the computer driver's route comes back, aimed past the respawn point: %s" % [kept])
	var from := cpu.position
	for t in 200:
		race.step(CarSim.INPUT_ACCELERATE)
	var on := [cpu.crash_state, trail.size() > n - 3, _flat(cpu.position, from) > 2048.0]
	_expect(on == [0, true, true], "respawner: the computer driver drives on after a respawn: %s" % [on])


## The guide points of `race` a respawn can stand on that are off the road,
## looked for at ground height, else under the sky.
static func _respawn_misses(plugin: Object, race: Race) -> Array:
	var misses := []
	for piece in race.map.path.size():
		for step in race.map.guide_points(piece).size():
			var entry := {"piece": piece, "line": piece, "index": step, "y": 0.0, "path": {}}
			var at: Vector3 = _point(plugin, race, entry)["position"]
			if not (_road_at(race, at, 16) or _road_at(race, at, 3000)):
				misses.append("%d(0x%02x) step %d" % [piece, race.map.path[piece].element, step])
	return misses


static func _road_at(race: Race, at: Vector3, y: int) -> bool:
	var under: int = SimPlugins.surface_at(race, Vector3i(int(at.x), y, int(at.z + CarSim.Z_OFFSET)))["surface"]
	return under >= TrackMap.ROAD and under <= TrackMap.ICE


## A place counts only upright with every wheel on road: a wheel on grass or
## a tunnel's ceiling adds none, a banked road does.
func _check_respawn_rule(plugin: Object) -> void:
	var race := _plugin_race()
	var sim := _respawner_sim(race)
	var car := race.player
	var trail: Array = car.data_of("respawner")["trail"]
	var piece := 3
	var line := race.map.guide_points(piece)
	var first := Vector3(line[0] + line[1]) / 2.0
	car.guide.piece_now = piece
	car.guide.point_piece = piece
	car.guide.point_index = 1
	car.guide.point = line[1]
	car.position = Vector3(first.x, 0, first.z - CarSim.Z_OFFSET)
	var sizes := []
	for pose in [[[1, 1, 4, 1], 0.0], [[1, 1, 1, 1], PI], [[1, 1, 1, 1], 0.5]]:
		car.surface_whl.assign(pose[0])
		car.roll = pose[1]
		plugin.call("_sim_tick_end", sim)
		sizes.append(trail.size())
	_expect(sizes == [1, 1, 2], "respawner: grass, upside down, banked make the trail %s long (want [1, 1, 2])" % [sizes])
	car.roll = 0.0
	car.position = Vector3(line[1].x, 0, line[1].z - CarSim.Z_OFFSET)
	plugin.call("_sim_tick_end", sim)
	_expect(int(trail[trail.size() - 1]["index"]) == 0, "respawner: a car standing on the point it steers for keeps the point before it (%d)" % trail[trail.size() - 1]["index"])
	var twist := -1
	for i in race.map.path.size():
		if twist < 0 and TrackObjects.TABLE[race.map.path[i].element][0] in ["loop", "vcor"]:
			twist = i
	if twist < 0:
		_expect(false, "respawner: the track has no loop or corkscrew")
		return
	var loop := race.map.guide_points(twist)
	var at := Vector3(loop[0] + loop[1]) / 2.0
	car.guide.piece_now = twist
	car.guide.point_piece = twist
	car.guide.point = loop[1]
	car.position = Vector3(at.x, 0, at.z - CarSim.Z_OFFSET)
	plugin.call("_sim_tick_end", sim)
	_expect(twist >= 0 and trail.size() == 2, "respawner: a loop or corkscrew (piece %d) adds nothing, so a respawn goes before it" % twist)
	var road := []
	for i in twist:
		road.append({"piece": i})
	var before: int = plugin.call("_run_up", sim.path(), road, twist - 1)
	var run := 0
	for i in range(before + 1, twist):
		var tiles: Rect2i = race.map.path[i]["tiles"]
		run += maxi(tiles.size.x, tiles.size.y)
	var plain: int = plugin.call("_run_up", sim.path(), road, 2)
	_expect(run >= 3 and run <= 4 and plain == 2, "respawner: before a stunt the respawn goes %d tiles back (at least 3), elsewhere none" % run)


## In DEFAULT.TRK's first pipe: a point stands on the pipe's bottom, and a
## spot recorded on its wall keeps the height of the way in.
func _check_respawn_pipe(plugin: Object) -> void:
	var race := _plugin_race()
	var sim := _respawner_sim(race)
	var path := race.map.path
	var pipe := -1
	for i in range(1, path.size()):
		if pipe < 0 and TrackObjects.TABLE[path[i].element][0] == "pipe":
			pipe = i
	if pipe < 0:
		_expect(false, "respawner: no pipe on DEFAULT.TRK")
		return
	var tube := race.map.guide_points(pipe)
	var along := tube[1] - tube[0]
	var at: Vector3 = _point(plugin, race, {"piece": pipe, "line": pipe, "index": 0, "y": 0.0, "path": {}})["position"]
	var across := floori(at.z + CarSim.Z_OFFSET) if absi(along.x) >= absi(along.z) else floori(at.x)
	_expect(across & 0x3FF == 512, "respawner: a point in a pipe stands on its bottom (%d from the tile's edge)" % (across & 0x3FF))
	var car := race.player
	var trail: Array = car.data_of("respawner")["trail"]
	trail.append({"piece": pipe - 1, "line": pipe - 1, "index": 0, "y": 2.0, "path": {}})
	var on_wall := Vector3(tube[0] + tube[1]) / 2.0
	car.guide.piece_now = pipe
	car.guide.point_piece = pipe
	car.guide.point_index = 1
	car.guide.point = tube[1]
	car.position = Vector3(on_wall.x, 121.0, on_wall.z - CarSim.Z_OFFSET)
	plugin.call("_sim_tick_end", sim)
	var kept: Dictionary = trail[trail.size() - 1]
	_expect(int(kept.get("line", -1)) == pipe and float(kept["y"]) == 2.0, "respawner: a spot on a pipe's wall keeps the height of the way in (%s)" % kept.get("y"))


## The minimap's and the path indicator's lost rules: a crash shows the next
## tile after 1.5 seconds, a finish never does.
func _check_lost_rules() -> void:
	var race := _default_race()
	var info := _found("path_indicator")
	if race == null or info == null:
		_expect(false, "lost rules: no DEFAULT.TRK in STUNTS_DIR, or no path indicator")
		return
	var path: Array = race.map.path
	var piece := 1
	var e: Dictionary = path[piece]
	var body := Vector3((e.col + 0.5) * 1024.0, 0.0, (e.row + 0.5) * 1024.0)
	var map_view: Object = load("res://plugins/minimap/map_view.gd").new()
	await _host.switch(info, true)
	var seat_class: GDScript = info.plugin.get_script().get_script_constant_map()["Seat"]
	var got := []
	for crash in [1, 2, 3]:
		var me := {"piece": piece, "crash": crash, "body": body, "on_ground": true, "going_back": false, "arrow": 0, "respawned": -1}
		map_view.set("_frame", {"path": path})
		map_view.set("_lost", false)
		map_view.set("_crash_at", -1.0)
		var seat: Object = seat_class.new()
		seat.set("path", path)
		seat.set("cover", info.plugin.call("_cover", path))
		var targets := {}
		for i in 41:
			var t := i * 0.05
			map_view.call("_track_lost", me, t, 0.05)
			targets = info.plugin.call("_targets", seat, me, piece, t, 0.05)
		got.append([crash, map_view.get("_lost"), not targets.is_empty()])
	_expect(got == [[1, true, true], [2, true, true], [3, false, false]], "lost rules: [crash state, minimap, path indicator] %s" % [got])
	var lost: Object = seat_class.new()
	lost.set("path", path)
	lost.set("cover", info.plugin.call("_cover", path))
	var crashed := {"piece": piece, "crash": 1, "body": body, "on_ground": true, "going_back": false, "arrow": 0, "respawned": -1}
	for i in 41:
		info.plugin.call("_targets", lost, crashed, piece, i * 0.05, 0.05)
	var back := crashed.duplicate()
	back["crash"] = 0
	back["respawned"] = 40
	var after: Dictionary = info.plugin.call("_targets", lost, back, piece, 2.05, 0.05)
	_expect(lost.get("lost") == false and after.is_empty(), "path indicator: a respawn ends being lost")
	map_view.set("_lost", false)
	map_view.set("_crash_at", -1.0)
	for i in 41:
		map_view.call("_track_lost", crashed, i * 0.05, 0.05)
	var was_lost: bool = map_view.get("_lost")
	map_view.call("_track_lost", back, 2.05, 0.05)
	_expect(was_lost and map_view.get("_lost") == false, "minimap: a respawn ends being lost")
	var next: int = path[piece]["next"]
	var on_next := Vector3((path[next].col + 0.5) * 1024.0, 0.0, (path[next].row + 0.5) * 1024.0)
	var off_path := Vector3(-5000.0, 0.0, -5000.0)
	var drive := {"piece": piece, "crash": 0, "body": body, "on_ground": true, "going_back": false, "arrow": 0, "respawned": -1}
	var scripts := {
		"off the path": [[30, {"body": off_path}]],
		"flying off the path": [[30, {"body": off_path, "on_ground": false}]],
		"going back": [[5, {"going_back": true}], [5, {}]],
		"arrow 3": [[5, {"arrow": 3}], [5, {}]],
		"back on the next piece": [[5, {"going_back": true}], [5, {"piece": next, "body": on_next}]],
		"a piece off the goals": [[5, {"arrow": 3}], [5, {"piece": mini(next + 1, path.size() - 1), "body": on_next}]],
	}
	for name: String in scripts:
		map_view.set("_lost", false)
		map_view.set("_crash_at", -1.0)
		map_view.set("_off_for", 0.0)
		var twin: Object = seat_class.new()
		twin.set("path", path)
		twin.set("cover", info.plugin.call("_cover", path))
		var apart := []
		var tick := 0
		for step: Array in scripts[name]:
			var frame := drive.duplicate()
			frame.merge(step[1], true)
			for i in int(step[0]):
				var t := tick * 0.05
				map_view.call("_track_lost", frame, t, 0.05)
				info.plugin.call("_targets", twin, frame, int(frame["piece"]), t, 0.05)
				if map_view.get("_lost") != twin.get("lost"):
					apart.append(tick)
				tick += 1
		_expect(apart.is_empty(), "lost rules: the minimap and the path indicator agree, %s (apart at ticks %s)" % [name, apart])
	var gone := MeshInstance3D.new()
	gone.free()
	var kept := MeshInstance3D.new()
	info.plugin.call("_free", {"nodes": [gone, kept], "arrow": null})
	_expect(kept.is_queued_for_deletion(), "path indicator: freeing skips a node the race freed first")
	kept.free()
	map_view.free()
	await _host.switch(info, false)


## Boost pays a bounce as one jump once it settles, a long drop pays, and a
## short one does not.
## A respawn takes back the fills after its point.
func _check_boost_once() -> void:
	var boost: GDScript = load("res://plugins/boost/main.gd")
	var state_class: GDScript = boost.get_script_constant_map()["BoostState"]
	var race := _default_race()
	var car := race.player
	var car_state := StuntsPlugin.SimCar.new(car, "boost")
	var sim := StuntsPlugin.SimApi.new("boost", null, race)
	var s: Object = state_class.new()
	var hop := func(st: Object, ticks: int, climb: int) -> void:
		for t in ticks:
			car.on_ground = false
			car.wheels.body.y = (climb * mini(t, ticks - t)) * 64
			boost.call("_jump_tick", st, car_state, 1)
		car.on_ground = true
		boost.call("_jump_tick", st, car_state, 1)
	hop.call(s, 20, 4)
	hop.call(s, 20, 4)
	for t in 15:
		boost.call("_jump_tick", s, car_state, 1)
	_expect(s.get("meter") == 40 * 15 / 4 + 75, "boost: a bounce is one jump (meter %d)" % s.get("meter"))
	var fall: Object = state_class.new()
	hop.call(fall, 30, -4)
	for t in 15:
		boost.call("_jump_tick", fall, car_state, 1)
	_expect(fall.get("meter") == 30 * 15 / 4 + 75, "boost: a long drop pays (meter %d)" % fall.get("meter"))
	var step: Object = state_class.new()
	hop.call(step, 10, -4)
	for t in 15:
		boost.call("_jump_tick", step, car_state, 1)
	_expect(step.get("meter") == 0, "boost: a short drop pays nothing (meter %d)" % step.get("meter"))
	var back: Object = state_class.new()
	back.set("meter", 350)
	back.set("entered", {Vector2i(0, 3): 1, Vector2i(0, 9): 2, Vector2i(0, 5): 3})
	back.set("fills", [Vector2i(1, 100), Vector2i(2, 50), Vector2i(3, 200)] as Array[Vector2i])
	boost.call("_take_back", back, Vector2i(0, 9))
	var left := [back.get("meter"), (back.get("entered") as Dictionary).has(Vector2i(0, 5))]
	_expect(left == [150, false], "boost: a respawn takes back later fills, by driving order: %s" % [left])
	var opts: Object = state_class.new()
	opts.set("full", 200)
	opts.set("payout", 50)
	boost.call("_fill", opts, 150)
	var halved: int = opts.get("meter")
	boost.call("_fill", opts, 300)
	var paid := [halved, opts.get("meter")]
	_expect(paid == [75, 200], "boost: the payout %% and the full meter: %s" % [paid])
	var plugin: Object = boost.new()
	var state: Object = state_class.new()
	car.on_ground = false
	for t in 30:
		plugin.call("_car_tick", sim, car_state, state)
	car.respawn(car.respawn_point())
	car.on_ground = true
	for t in 30:
		plugin.call("_car_tick", sim, car_state, state)
	_expect(state.get("meter") == 0, "boost: a respawn in the air is no landing (meter %d)" % state.get("meter"))
	if plugin is Node:
		(plugin as Node).free()


## The analog plugin's stick at full lock steps the wheel as a held key does,
## tick by tick, from several speeds and angles at both frame rates.
func _check_steer_step() -> void:
	var analog: GDScript = load("res://plugins/analog_controls/main.gd")
	var race := _default_race(true)
	var key_car := race.player
	var stick_car := race.opponent
	var fps := race.state.fps
	var same := true
	var compared := 0
	for rate in [20, 10]:
		race.state.fps = rate
		for speed in [0, 0x4000, 0x8000, 0xF000]:
			for angle in [-200, -5, 0, 100]:
				for side in [1, 2]:
					key_car.speed2 = speed
					key_car.steering_angle = angle
					stick_car.speed2 = speed
					stick_car.steering_angle = angle
					for tick in 30:
						if key_car.steer_pull(side) == 0:
							break  # the key centres the wheel here, the stick has no step
						key_car._update_steering(side)
						analog.call("_steer_toward", stick_car, 0xF0 if side == 1 else -0xF0)
						compared += 1
						same = same and key_car.steering_angle == stick_car.steering_angle
	race.state.fps = fps
	_expect(same and compared > 0, "steering: the stick's step matches the held key's (%d ticks)" % compared)


## GameFiles.gives: a plugin's layer holds a file in any case; no one else's.
func _check_song_files() -> void:
	var info := _found("quiet_intro")
	var other := _found("boost")
	GameFiles.add_bytes(info, "SKIDTITL.KMS", PackedByteArray([1]))
	var got := [GameFiles.gives(info, "skidtitl.kms"), GameFiles.gives(other, "SKIDTITL.KMS"), GameFiles.gives(info, "SKIDSLCT.KMS")]
	GameFiles.remove_plugin(info)
	got.append(GameFiles.gives(info, "SKIDTITL.KMS"))
	_expect(got == [true, false, false, false], "song files: [own, other's, other file, removed] %s" % [got])


## The car menu's shadow overlay compiles with the stage's code in it. A
## shader that does not compile lists no uniforms.
func _check_shadow_overlay() -> void:
	var info := _found("shadows")
	await _host.switch(info, true)
	var stage: GDScript = load("res://plugins/shadows/stage.gd")
	var menu: GDScript = load("res://plugins/shadows/menu_shadow.gd")
	var shader := Shader.new()
	shader.code = menu.overlay_code(stage, ViewRegistry.MENU_VIEW)
	var uniforms := shader.get_shader_uniform_list().size()
	_expect(uniforms > 0, "shadows: the car menu's overlay compiles (%d uniforms)" % uniforms)
	await _host.switch(info, false)


## C, F2/F3 and D with cameras in modes 1 and 2's places: in a drive, then
## in a replay, where they are out and the original's four come back.
func _check_stand_ins() -> void:
	var info := _found("chase_cam")
	await _host.switch(info, true)
	var view := TrackView.new()
	view.race = _default_race()
	view.views = _game.views
	view.camera = Camera3D.new()
	var cam := view.drive_camera
	var seen := func(keys: String) -> Array:
		var out := []
		for k in keys:
			cam.key(k)
			out.append(cam.plugin_camera_id().get_slice(".", 1) if cam.plugin_camera >= 0 else str(view.rig.mode))
		return out
	cam.set_mode(0)
	var drive: Array = seen.call("ccccc23")
	var want := ["near", "medium", "tv", "0", "near", "near", "medium"]
	_expect(drive == want, "stand-ins: a drive's C, C, ... F2, F3 %s" % [drive])
	view.dashboard = Dashboard.new()
	view.dashboard.view_bottom = 150  # a dashboard narrows the projection
	var dash := func(keys: String) -> Array:
		var out := []
		for k in keys:
			cam.key(k)
			out.append(cam.dash_visible())
		return out
	cam.set_mode(0)
	var shown: Array = dash.call("cdcc1dc1")
	var shown_want := [false, true, false, false, true, false, true, false]
	_expect(shown == shown_want, "stand-ins: own dashboard switches, cockpit's kept %s" % [shown])
	cam.set_mode(0)
	cam.key("c")
	cam.key("c")  # Medium, whose dashboard is still off
	var whole := view.camera.projection == Camera3D.PROJECTION_PERSPECTIVE
	_expect(whole, "stand-ins: no dashboard, so the whole picture's projection")
	view.dashboard = null
	cam.set_mode(0)
	cam.key("c")
	var on_switch := cam.fresh
	cam.fresh = false
	cam.key("c")
	_expect(on_switch and cam.fresh, "stand-ins: fresh on each switch")
	cam.fresh = false
	view.race.state.intro_active = true
	view.race.skip_intro()
	view._after_step()
	_expect(cam.fresh, "stand-ins: fresh when the truck's drive ends")
	cam.set_mode(0)
	cam.key("c")
	view.race.state.replaying = true
	cam.replay_started()
	var gave_way := [cam.plugin_camera, view.rig.mode]
	_expect(gave_way == [-1, 1], "stand-ins: a replay's start gives Near's place back %s" % [gave_way])
	cam.set_mode(0)
	var replay: Array = seen.call("cccc23")
	_expect(replay == ["1", "2", "3", "0", "1", "2"], "stand-ins: a replay's C and F keys %s" % [replay])
	_expect(cam.plugin_camera_index("chase_cam.near") == -1, "stand-ins: a replay carries none in")
	_check_ground(view)
	_check_seat_cameras()
	view.camera.free()
	view.free()
	await _off(info)


## Player 2's seat view, in a race with two cars, cycles C to Near too.
func _check_seat_cameras() -> void:
	var leader := TrackView.new()
	leader.race = _default_race(true)
	var seat := TrackView.new()
	seat.leader = leader
	leader.follower = seat
	seat.seat = 1
	seat.race = leader.race
	seat._own_rig = CameraRig.new()
	seat._own_rig.source = leader.race.camera
	seat.views = _game.views
	seat.camera = Camera3D.new()
	seat.drive_camera.set_mode(0)
	seat.drive_camera.key("c")
	var shown := seat.drive_camera.plugin_camera_id()
	_expect(shown == "chase_cam.near", "seat view: C reaches Near (%s)" % shown)
	seat.camera.free()
	seat.free()
	leader.free()


## The frame's ground on the first raised tile centre: the probe's height,
## converted.
func _check_ground(view: TrackView) -> void:
	var views := PluginViews.new(view, null, _game.views)
	var at := Vector3i.ZERO
	var want := 0
	for i in Track.SIZE * Track.SIZE:
		at = Vector3i(roundi((i % Track.SIZE + 0.5) * 1024.0), 2000, roundi((i / Track.SIZE + 0.5) * 1024.0))
		want = int(SimPlugins.surface_at(view.race, at, false)["height"])
		if want > 0:
			break
	var got := views.ground(Vector3(at.x, at.y, -at.z) * ShapeMesh.SCALE)
	var ok := want > 0 and is_equal_approx(got, want * ShapeMesh.SCALE)
	_expect(ok, "ground: %s at %s, the probe's %s" % [got, at, want])
