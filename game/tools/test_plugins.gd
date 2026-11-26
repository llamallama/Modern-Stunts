extends HeadlessTool
## Switches each plugin, example and the sample off, on and off, then tries
## the car and option calls; once off, nothing may name or reach a plugin.

## Not searched: they name plugins by id by design, or lead back to the roots.
var _skip: Array = [GameSettings, PluginInfo, PluginHost, Game]

var _game: Game
var _host: PluginHost
var _bad := 0


func _init() -> void:
	_run.call_deferred()


func _run() -> void:
	_game = Game.new()
	_game.settings.path = ""
	_game.input = InputRouter.new(_game.settings)
	root.add_child(_game.input)
	_game.sounds.game = _game
	ViewRegistry.current = _game.views
	_host = PluginHost.new(_game, _game.settings)
	_game.plugins = _host
	_host.use_temp_data()
	var game_dir := OS.get_environment("STUNTS_DIR")
	var has_folder := FileAccess.file_exists(game_dir.path_join("GAME1.P3S"))
	if has_folder:
		_open_game_folder(game_dir)
	var docs := ProjectSettings.globalize_path("res://../docs")
	_host.discover(PackedStringArray([docs.path_join("plugin_examples"), docs]))
	_host.load_enabled()
	_game.input.host = _host
	if _host.found.is_empty():
		print("no plugins found")
		finish(2)
		return
	for info in _host.found:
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
	print("%d plugins, %d leftovers" % [_host.found.size(), _bad])
	await _check_calls(_host.found[0])
	await _check_music(_host.found[0])
	await _check_lights(_host.found[0])
	await _check_rumble_switch(_host.found[0])
	_check_scales()
	_check_car_rumble()
	_check_rumble_feel()
	_check_drawings()
	_check_respawn()
	_check_path()
	await _check_respawner()
	await _check_lost_rules()
	_check_boost_once()
	_check_circle()
	_check_input_tables()
	_check_steer_step()
	_check_seat_devices()
	_check_camera_offset()
	_check_camera_offset_hostile()
	_check_dashboard_base()
	_check_song_files()
	_check_evaluation_lines()
	await _check_stand_ins()
	_check_shading_markers()
	_check_option_problem()
	_check_replay_round_trip()
	_check_state_copy()
	_check_record_shift()
	finish(1 if _bad else 0)


## DrawingShading.compose through every drawing template: with no stage the
## template comes back as it was, with one each marker is replaced once.
func _check_shading_markers() -> void:
	var stretch: String = ShapeMesh.H_STRETCH
	var bias := str(ShapeMesh.LAYER_DEPTH_BIAS)
	var push := str(ShapeMesh.LAYER_DEPTH_PUSH)
	var track_bias := str(TrackMesh.LAYER_DEPTH_BIAS)
	var track_push := str(TrackMesh.LAYER_DEPTH_PUSH)
	var track_line: String = TrackMesh.LINE_SHADER_CODE.replace("LINE_PUSH", track_push).replace("LINE_BIAS", track_bias) % [stretch, stretch, stretch]
	var shape_line: String = ShapeMesh.LINE_SHADER_CODE.replace("LINE_BIAS", bias) % [stretch, stretch, stretch]
	var templates := {
		"track faces": [TrackMesh.SHADER_CODE % ["", track_push, track_bias, stretch, ""], DrawingShading.Kind.FACES],
		"track hatch": [TrackMesh.SHADER_CODE % [TrackMesh.HATCH_UNIFORM, track_push, track_bias, stretch, TrackMesh.HATCH_CODE], DrawingShading.Kind.FACES],
		"track lines": [track_line, DrawingShading.Kind.LINES],
		"shape faces": [ShapeMesh.SHADER_CODE % [push, bias, stretch, ""], DrawingShading.Kind.FACES],
		"shape decals": [ShapeMesh.decal_shader_code(), DrawingShading.Kind.DECALS],
		"shape lines": [shape_line, DrawingShading.Kind.LINES],
		"shape spheres": [ShapeMesh.SPHERE_SHADER_CODE % [bias, stretch], DrawingShading.Kind.SPHERES],
	}
	var stage := {"code": "//STAGE_CODE"}
	for name: String in templates:
		var code: String = templates[name][0]
		var kind: int = templates[name][1]
		var one := true
		for marker: String in [DrawingShading.DECLARE, DrawingShading.VERTEX, DrawingShading.DEPTH, DrawingShading.END]:
			one = one and code.count(marker) == 1
		var out := DrawingShading.compose(code, stage, 1, kind)
		var replaced := not out.contains("//SHADE_") and out.count("//STAGE_CODE") == 1 and out.count("#define STAGE_SEAT 1") == 1 \
				and out.count("shade_world = ") == 1 and out.count("stage_depth(") == 1 and out.count("stage_shade(") == 1
		_expect(one and replaced and DrawingShading.compose(code, {}, 1, kind) == code, "shading markers: %s" % name)


## race_option_problem names options of a plugin the replay lacks, and nothing
## for options and plugins that match.
func _check_option_problem() -> void:
	_expect(_host.race_option_problem({"nope": {"k": 1}}, {}) == PackedStringArray(["nope: options, not in it"]), "option problem: options without their plugin")
	_expect(_host.race_option_problem({}, {"nope": "1"}).is_empty(), "option problem: a plugin that is not loaded")
	_expect(_host.race_option_problem({}, {}).is_empty(), "option problem: none")


## A drive recorded in Race, written as a .RPL, read back and replayed in a
## fresh race ends where the drive ended.
func _check_replay_round_trip() -> void:
	var dir := OS.get_environment("STUNTS_DIR")
	var track := Track.load_file(dir + "DEFAULT.TRK")
	var drive := _default_race()
	if track == null or drive == null:
		_expect(false, "replay round trip: no DEFAULT.TRK in STUNTS_DIR")
		return
	var ticks := 300
	for t in ticks:
		var input := CarSim.INPUT_ACCELERATE | (CarSim.INPUT_STEER_LEFT if t >= 150 else 0)
		drive.record(input)
		drive.step(input)
	var path := "user://round_trip.RPL"
	var err := ReplayFile.write_file(path, {"car": "COUN", "track": "DEFAULT"}, track, drive.rpl, drive.state.fps, ticks)
	var read := ReplayFile.load_file(path)
	DirAccess.remove_absolute(path)
	if err != OK or read == null:
		_expect(false, "replay round trip: the file does not write and read (%s)" % err)
		return
	_expect(read.inputs == drive.rpl and read.frames == ticks and read.fps == drive.state.fps and read.player_car == "COUN" and read.track_name == "DEFAULT", "replay round trip: the file holds the drive")
	var again := _default_race()
	again.state.replaying = true
	again.rpl = read.inputs
	for t in read.frames:
		again.step_replay()
	var same := again.state.game_frame == drive.state.game_frame and again.player.position == drive.player.position \
			and again.player.speed == drive.player.speed and again.player.heading_units == drive.player.heading_units
	_expect(same and drive.player.speed > 0, "replay round trip: the replay ends where the drive ended")


## A StateCopy put back makes the next ticks the same ticks again.
func _check_state_copy() -> void:
	var race := _default_race()
	if race == null:
		_expect(false, "state copy: no DEFAULT.TRK in STUNTS_DIR")
		return
	for t in 100:
		race.step(CarSim.INPUT_ACCELERATE)
	var copy := StateCopy.take(race)
	var ends := []
	for round in 2:
		for t in 60:
			race.step(CarSim.INPUT_ACCELERATE | CarSim.INPUT_STEER_RIGHT)
		ends.append([race.state.game_frame, race.player.position, race.player.speed, race.player.heading_units])
		copy.restore(race)
	_expect(ends[0] == ends[1] and ends[0][0] == 160 and ends[0][2] > 0, "state copy: a restored race repeats its ticks: %s" % [ends])


## Race.record on a full buffer: the first call asks, the next shifts the
## buffer back by 30 seconds and moves the frame count with it.
func _check_record_shift() -> void:
	var race := _default_race()
	if race == null:
		_expect(false, "record shift: no DEFAULT.TRK in STUNTS_DIR")
		return
	var shift := race.state.fps * 30
	race.rpl.resize(ReplayFile.BUFFER_SIZE)
	race.rpl[shift] = 7
	race.state.game_frame = ReplayFile.BUFFER_SIZE
	var asked := race.record(1)
	var shifted := race.record(2)
	var got := [asked, shifted, race.rpl.size(), race.rpl[0], race.rpl[race.rpl.size() - 1], race.state.elapsed_time1, race.state.game_frame]
	_expect(got == [1, 0, ReplayFile.BUFFER_SIZE - shift + 1, 7, 2, shift, ReplayFile.BUFFER_SIZE - shift], "record shift: %s" % [got])


## The car paint and option calls while on; once off, each does nothing.
func _check_calls(info: PluginInfo) -> void:
	await _host.switch(info, true)
	var plugin := info.plugin
	var dir := OS.get_environment("STUNTS_DIR")
	if FileAccess.file_exists(dir.path_join("GAME1.P3S")):
		_check_cars(plugin, dir)
	else:
		print("cars: skipped (no STUNTS_DIR game folder)")
	var told := []
	var listen := func(id: String, key: String, value: Variant) -> void:
		told.append([id, key, value])
		plugin.set_option(key, "again")
	_host.add_hook("option_changed", listen, 0, info.id)
	plugin.set_option("test.key", 1)
	plugin.set_option("test.key", "again")
	_expect(told == [[info.id, "test.key", 1]] and plugin.get_option("test.key") == "again",
		"set_option: option_changed once, not re-entered: %s" % [told])
	await _off(info)
	var options_before := info.options.duplicate(true)
	var got := [plugin.drive_opponent(func(_race: Race) -> int: return 0), plugin.add_data(),
		plugin.game_file("CARCOUN.RES").size(), plugin.cars().size(), plugin.copy_car("COUN", "XOFF"),
		plugin.repaint_car("COUN", func(p: Dictionary) -> PackedByteArray: return p["materials"]),
		plugin.declare_option("late", {"type": "bool", "default": false})]
	_expect(got == [false, 0, 0, 0, false, -1, false], "calls after switch-off: %s" % [got])
	_expect(info.options == options_before, "declare_option after switch-off left an option")


## Music held by set_paused stays held when the music comes on, and is freed
## with its owner. Game is outside the tree here, so nothing may play.
func _check_music(info: PluginInfo) -> void:
	await _host.switch(info, true)
	_game.settings.set_music(0)
	var tone := AudioStreamWAV.new()
	var silence := PackedByteArray()
	silence.resize(800)
	tone.data = silence
	var player := _game.sounds.play_music(tone, 0.0, Callable(), info.id)
	_game.sounds.set_paused(player, true)
	_game.settings.set_music(1)
	_game.sounds.set_music(1)
	var waits := player != null and not player.playing
	await _off(info)
	var gone := not is_instance_valid(player) or player.is_queued_for_deletion()
	_expect(waits and gone, "play_music: held after the music comes on %s, gone with its owner %s" % [waits, gone])


## Outside a race a plugin's light colour waits and the default shows; the
## colour goes with its owner, and quitting shows the default. Device 5 is fake.
func _check_lights(info: PluginInfo) -> void:
	await _host.switch(info, true)
	var pads := Controllers.new(_game, _game.input, _game.settings)
	pads._devices[5] = {}
	pads.set_light(5, Color.MAGENTA, info.id)
	pads._update_lights()
	var waits: bool = pads._lights[5] == pads.default_light(5) and pads._light_overrides.has(5)
	await _off(info)
	pads.remove_owner(info.id)
	var gone := not pads._light_overrides.has(5)
	pads._lights[5] = Color.MAGENTA
	pads.quit()
	var reset: bool = pads._lights[5] == pads.default_light(5)
	_expect(waits and gone and reset, "lights: default outside a race %s, gone with its owner %s, default on quit %s" % [waits, gone, reset])


## A plugin's rumble switch beats Rumble for its controller alone and goes
## with its owner. Device 5 is fake.
func _check_rumble_switch(info: PluginInfo) -> void:
	await _host.switch(info, true)
	var pads := Controllers.new(_game, _game.input, _game.settings)
	pads._devices[5] = {}
	pads._devices[6] = {}
	pads.rumble_on = true
	pads.set_device_rumble(5, false, info.id)
	var got := [pads.rumble_on_for(5), pads.rumble_on_for(6)]
	pads.rumble_on = false
	got.append(pads.rumble_on_for(5))
	pads.set_device_rumble(5, true, info.id)
	got.append(pads.rumble_on_for(5))
	got.append(pads.rumble_on_for(6))
	await _off(info)
	pads.remove_owner(info.id)
	got.append(pads.rumble_on_for(5))
	pads._devices.clear()
	pads.quit()
	_expect(got == [false, true, false, true, false, false], "rumble switch: %s" % [got])


## A timed scale beats a lasting one set meanwhile, which follows when it ends.
func _check_scales() -> void:
	var blank := PackedByteArray()
	blank.resize(CarData.SIMD_SIZE)
	blank.encode_u16(2, 1)  # a mass of 0 is refused
	var car := CarSim.new(CarData.parse(blank))
	car.set_power(128, 2)
	car.set_power(200)
	car.set_brakes(64, 1)
	var during := [car.power_scale, car.brake_scale]
	car.count_scales()
	var after_one := [car.power_scale, car.brake_scale]
	car.count_scales()
	var got := [during, after_one, car.power_scale, car.grip_scale]
	_expect(got == [[128, 64], [128, 256], 200, 256], "set_power, set_brakes timings: %s" % [got])


## The player's car rumble: a wall, a hard landing for two ticks, a skid on
## ice, grass at speed, none with its kind off, and nothing once crashed.
func _check_car_rumble() -> void:
	var blank := PackedByteArray()
	blank.resize(CarData.SIMD_SIZE)
	blank.encode_u16(2, 1)  # a mass of 0 is refused
	var car := CarSim.new(CarData.parse(blank))
	var pads := Controllers.new(_game, _game.input, _game.settings)
	car.skid = 0x11
	var got := [pads._car_rumble(car)]
	car.skid = 0x21
	car.landed_tick = 7
	car.landed_fall = 0x5AEB
	got.append(pads._car_rumble(car))
	car.skid = 1
	got.append(pads._car_rumble(car))
	got.append(pads._car_rumble(car))
	car.skid = 5
	car.surface_whl = [3, 3, 3, 3]
	got.append(pads._car_rumble(car))
	car.skid = 1
	car.surface_whl = [4, 4, 0, 0]
	car.speed2 = 120 << 8
	got.append(pads._car_rumble(car))
	pads.rumble_off = {"ground": true}
	got.append(pads._car_rumble(car))
	pads.rumble_off = {}
	car.crash_state = 1
	car.skid = 0x31
	got.append(pads._car_rumble(car))
	pads.quit()
	var want := [Vector2(0.6, 0.2), Vector2(0.1, 0.9), Vector2(0.1, 0.9), Vector2.ZERO,
		Vector2(0.05, 0.0), Vector2(0.05, 0.05), Vector2.ZERO, Vector2.ZERO]
	var ok := true
	for i in want.size():
		ok = ok and (got[i] as Vector2).is_equal_approx(want[i])
	_expect(ok, "car rumble: %s" % [got])


## A controller's rumble profile: the dead zone, the gain, the curve, and
## values as they are without one; every profile in controllers.json is whole.
func _check_rumble_feel() -> void:
	var got := [Controllers._shaped(0.05, [0.1, 1.0, 1.0]), Controllers._shaped(0.5, [0.0, 1.0, 0.6]),
		Controllers._shaped(0.25, [0.0, 0.5, 1.0]), Controllers._shaped(0.4, [])]
	var data: Dictionary = JSON.parse_string(FileAccess.get_file_as_string(Controllers.DATA))
	var whole := true
	for entry: Dictionary in data["controllers"]:
		var feel: Dictionary = entry.get("rumble", {})
		for motor in ["weak", "strong"]:
			whole = whole and (not feel.has(motor) or (feel[motor] as Array).size() == 3)
	var want := [0.0, 0.3, 0.5, 0.4]
	var ok := whole
	for i in want.size():
		ok = ok and is_equal_approx(got[i], want[i])
	_expect(ok, "rumble feel: %s, profiles whole %s" % [got, whole])


## TrackScenery.tile_drawings: each tile of DEFAULT.TRK's elements has its
## drawings, a bare tile has none.
func _check_drawings() -> void:
	var dir := OS.get_environment("STUNTS_DIR")
	if not FileAccess.file_exists(dir.path_join("DEFAULT.TRK")):
		_expect(false, "drawings: no DEFAULT.TRK in STUNTS_DIR")
		return
	var parent := Node3D.new()
	var scenery := TrackScenery.new(parent)
	var data := StuntsData.load_dir(dir)
	scenery.setup(Track.load_file(dir.path_join("DEFAULT.TRK")), TrackMesh.new(data))
	scenery.build()
	var found := 0
	var bare := 0
	for row in Track.SIZE:
		for col in Track.SIZE:
			var drawings := scenery.tile_drawings(col, row)
			var id := scenery.item_at(col, row)
			if id != 0 and id < TrackScenery.FILLER_MIN and not drawings.is_empty():
				var first: Dictionary = drawings[0]
				found += 1 if first["node"] is MeshInstance3D and data.shapes.has(first["shape_name"]) else 0
			elif id == 0 and drawings.is_empty():
				bare += 1
	_expect(found > 0 and bare > 0, "tile_drawings: %d element tiles, %d bare" % [found, bare])
	parent.free()


## TrackMap.path and CarSim.path_piece, next_path_piece on DEFAULT.TRK: the
## path is read-only and consistent, and the queries change nothing.
func _check_path() -> void:
	var dir := OS.get_environment("STUNTS_DIR")
	var pre := ResFile.load_file(dir + "GAME.PRE")
	var track := Track.load_file(dir + "DEFAULT.TRK")
	if pre == null or track == null:
		_expect(false, "path: no GAME.PRE or DEFAULT.TRK in STUNTS_DIR")
		return
	var ends := []
	var guided := []
	var start := Vector3.ZERO
	var heading := 0.0
	for query in [false, true]:
		var map := TrackMap.create(track, pre.chunks["wall"], pre.chunks["plan"])
		map.vm.set_var("framespersec", CarSim.TICKS_PER_SECOND)
		var count := map.vm.get_var("track_pieces_counter")
		_expect(count > 0 and map.path.size() == count and map.path.is_read_only(), "path: %d pieces for %d" % [map.path.size(), count])
		var bad := 0
		for r in Track.SIZE:
			for c in Track.SIZE:
				var item := map.item_at(c, r)
				if TrackMap.START_ELEMENTS.has(item):
					start = Vector3((c + 0.5) * 1024.0, 0.0, (r + 0.5) * 1024.0 - CarSim.Z_OFFSET)
					heading = int(TrackMap.START_ELEMENTS[item]) * TAU / 1024.0
		for e in map.path:
			var ok: bool = e.tiles.has_point(Vector2i(e.col, e.row)) and map.item_at(e.col, e.row) != 0 and e.is_read_only()
			for link in [e.next, e.fork]:
				ok = ok and link >= -1 and link < count
			bad += 0 if ok else 1
		_expect(bad == 0, "path: %d entries with a bad tile or link" % bad)
		var race := Race.new(map, CarData.load_car(dir, "COUN"))
		race.place(start, heading)
		var car := race.player
		var mismatch := 0
		for t in 120:
			race.step(CarSim.INPUT_ACCELERATE)
			if not query:
				guided.append(_guide_fields(car.guide))
			if query:
				var now := car.guide.piece_now
				var want: int = map.path[now].next
				var same: bool = car.path_piece() == now and car.next_path_piece() == maxi(want, 0)
				same = same and car.arrow() == car.guide.state45d and car.going_back() == (car.guide.state45b == 2)
				mismatch += 0 if same else 1
		_expect(mismatch == 0, "path: %d ticks where the queries differ from the guide" % mismatch)
		ends.append([car.position, car.heading_units])
	_expect(ends[0] == ends[1], "path: the queries changed the race: %s" % [ends])
	_check_own_tile(track, pre, start, heading, guided)


## A guide that keeps its own tile words (every two-player race) follows the
## path as the one that shares the VM's: same fields on each of the same ticks.
func _check_own_tile(track: Track, pre: ResFile, start: Vector3, heading: float, shared: Array) -> void:
	var map := TrackMap.create(track, pre.chunks["wall"], pre.chunks["plan"])
	map.vm.set_var("framespersec", CarSim.TICKS_PER_SECOND)
	var race := Race.new(map, CarData.load_car(OS.get_environment("STUNTS_DIR"), "COUN"))
	var guide := race.player.guide
	guide.own_tile = true
	race.place(start, heading)
	var differ := 0
	for t in shared.size():
		race.step(CarSim.INPUT_ACCELERATE)
		differ += 0 if _guide_fields(guide) == shared[t] else 1
	_expect(differ == 0, "own tile: %d of %d ticks differ from the shared VM words" % [differ, shared.size()])
	var at := guide.place()
	var moved := 0
	while guide.tile == at["tile"] and moved < 600:
		race.step(CarSim.INPUT_ACCELERATE)
		moved += 1
	_expect(guide.tile != at["tile"], "own tile: the car left the tile within %d ticks" % moved)
	var later := guide.tile.duplicate()
	var vm_words := guide._words()
	guide.back_to(at, false)
	_expect(guide.tile == at["tile"] and guide._words() == vm_words, "own tile: respawn point puts back the guide's tile, not the VM's")
	_expect(later != guide.tile, "own tile: the put-back tile differs from the later one")


func _guide_fields(g: TrackGuide) -> Array:
	return [g.piece_now, g.piece_prev, g.state45b, g.state45c, g.state45d, g.path_index, g.point, g.point_step, g.crossings, g.penalty, g.show_penalty]


## Race.respawn on DEFAULT.TRK: a crashed car that waits keeps the race on
## past 4 seconds, then drives on from a respawn point it gave earlier.
func _check_respawn() -> void:
	var dir := OS.get_environment("STUNTS_DIR")
	var pre := ResFile.load_file(dir + "GAME.PRE")
	var track := Track.load_file(dir + "DEFAULT.TRK")
	if pre == null or track == null:
		_expect(false, "respawn: no GAME.PRE or DEFAULT.TRK in STUNTS_DIR")
		return
	var map := TrackMap.create(track, pre.chunks["wall"], pre.chunks["plan"])
	map.vm.set_var("framespersec", CarSim.TICKS_PER_SECOND)
	var start := Vector3.ZERO
	var heading := 0.0
	for r in Track.SIZE:
		for c in Track.SIZE:
			var item := map.item_at(c, r)
			if TrackMap.START_ELEMENTS.has(item):
				start = Vector3((c + 0.5) * 1024.0, 0.0, (r + 0.5) * 1024.0 - CarSim.Z_OFFSET)
				heading = int(TrackMap.START_ELEMENTS[item]) * TAU / 1024.0
	var race := Race.new(map, CarData.load_car(dir, "COUN"))
	race.place(start, heading)
	var car := race.player
	car.respawns = true
	for t in 60:
		race.step(CarSim.INPUT_ACCELERATE)
	var point := car.respawn_point()
	for t in 60:
		race.step(CarSim.INPUT_ACCELERATE)
	var piece := car.guide.piece_now
	car.crash(1)
	for t in 5 * race.state.fps:
		race.step(0)
	var waited := [race.waits_respawn(car), race.state.race_over]
	var done := race.respawn(car, point)
	var at: Vector3 = point["position"]
	var back := [car.crash_state, race.state.end_kind, car.heading_units == point["heading"],
		car.guide.piece_now == point["path"]["piece"], absf(car.position.x - at.x) + absf(car.position.z - at.z) < 1.0]
	for t in 40:
		race.step(CarSim.INPUT_ACCELERATE)
	var got := [piece > 0, waited, done, back, car.crash_state, car.speed > 0]
	_expect(got == [true, [true, false], true, [0, 0, true, true, true], 0, true], "respawn: %s" % [got])


## DEFAULT.TRK's race from its start line, with computer driver 1 as the
## opponent when `opponent`; null without the files.
func _default_race(opponent := false) -> Race:
	var dir := OS.get_environment("STUNTS_DIR")
	var pre := ResFile.load_file(dir + "GAME.PRE")
	var track := Track.load_file(dir + "DEFAULT.TRK")
	if pre == null or track == null:
		return null
	var map := TrackMap.create(track, pre.chunks["wall"], pre.chunks["plan"])
	map.vm.set_var("framespersec", CarSim.TICKS_PER_SECOND)
	var start := Vector3.ZERO
	var heading := 0.0
	for r in Track.SIZE:
		for c in Track.SIZE:
			var item := map.item_at(c, r)
			if TrackMap.START_ELEMENTS.has(item):
				start = Vector3((c + 0.5) * 1024.0, 0.0, (r + 0.5) * 1024.0 - CarSim.Z_OFFSET)
				heading = int(TrackMap.START_ELEMENTS[item]) * TAU / 1024.0
	var driver: OpponentData = OpponentData.load_driver(dir, 1) if opponent else null
	var race := Race.new(map, CarData.load_car(dir, "COUN"), driver, CarData.load_car(dir, "COUN") if opponent else null)
	race.place(start, heading)
	return race


func _found(id: String) -> PluginInfo:
	for info in _host.found:
		if info.id == id:
			return info
	return null


## One tick with a sim plugin's hooks around it, as the race runs them.
static func _tick(plugin: Object, race: Race, input: int, bits := 0) -> void:
	race.state.plugin_bits = bits
	plugin.call("_sim_before_player", race)
	race.step(input, bits)
	plugin.call("_sim_tick_end", race)


static func _flat(a: Vector3, b: Vector3) -> float:
	return Vector2(a.x - b.x, a.z - b.z).length()


## The respawner plugin on DEFAULT.TRK: one player keeps the original's crash
## by default; respawns face along the road and never add up; another car on
## a point sends the car to an older one; a blocked press lapses.
func _check_respawner() -> void:
	var info := _found("respawner")
	var race := _default_race()
	if info == null or race == null:
		_expect(false, "respawner: no plugin, or no DEFAULT.TRK in STUNTS_DIR")
		return
	await _host.switch(info, true)
	var plugin := info.plugin
	var car := race.player
	plugin.call("_sim_reset", race)
	_expect(car.respawns, "respawner: a one-player race respawns after a crash")
	for t in 240:
		_tick(plugin, race, CarSim.INPUT_ACCELERATE)
	var own: Dictionary = car.data_of(info.id)
	var trail: Array = own["trail"]
	var n := trail.size()
	var bad := _respawn_misses(plugin, race)
	_expect(bad.is_empty(), "respawner: every point a respawn stands on is road (misses: %s)" % [bad])
	_check_respawn_pipe(plugin)
	var ahead: int = plugin.call("point_of", race, {"piece": 1, "line": 1, "index": 0, "y": 0.0, "path": {}})["heading"]
	_expect(ahead == int(trail[0]["start"]["heading"]), "respawner: the start's next piece faces as the start does (%d)" % ahead)
	_check_respawn_rule(plugin)
	_expect(n >= 5, "respawner: %d pieces in the trail after 12 seconds" % n)
	var want: Vector3 = plugin.call("point_of", race, trail[maxi(n - 4, 0)])["position"]
	var spots := []
	for crash in 2:
		car.crash(1)
		for t in 3 * race.state.fps + 2:
			_tick(plugin, race, 0)
		spots.append([car.crash_state, _flat(car.position, want) < 16.0])
	_expect(spots == [[0, true], [0, true]], "respawner: two crashes in a row land on the same point: %s" % [spots])
	var bit := _game.input.plugin_bit("respawner.use")
	for t in 60:
		_tick(plugin, race, CarSim.INPUT_ACCELERATE)
	trail = own["trail"]
	var last: Vector3 = plugin.call("point_of", race, trail[trail.size() - 1])["position"]
	_tick(plugin, race, 0, 1 << bit)
	_expect(bit >= 0 and _flat(car.position, last) < 16.0 and car.crash_state == 0, "respawner: the button goes to the last piece reached")
	var two := _default_race(true)
	plugin.call("_sim_reset", two)
	for t in 120:
		_tick(plugin, two, CarSim.INPUT_ACCELERATE)
	var points: Array = two.player.data_of(info.id)["trail"]
	var m := points.size()
	if m >= 2:
		two.opponent.crash(1)
		two.opponent.position = plugin.call("point_of", two, points[m - 1])["position"]
		_tick(plugin, two, 0, 1 << bit)
		var older: Vector3 = plugin.call("point_of", two, points[m - 2])["position"]
		_expect(_flat(two.player.position, older) < 16.0, "respawner: a wreck on the last point sends the car one point back")
	else:
		_expect(false, "respawner: only %d trail pieces with an opponent" % m)
	var still := _default_race(true)
	plugin.call("_sim_reset", still)
	var mine: Dictionary = still.player.data_of(info.id)
	var spot: Vector3 = plugin.call("point_of", still, mine["trail"][0])["position"]
	var presses := []
	for t in still.state.fps + 2:
		still.opponent.position = spot
		_tick(plugin, still, 0, (1 << bit) if t == 0 else 0)
		if t == 0 or t == still.state.fps - 1 or t == still.state.fps + 1:
			presses.append(mine["press"] >= 0)
	_expect(presses == [true, true, false], "respawner: a press on a point kept blocked lapses after 1 second: %s" % [presses])
	_check_respawn_computer(plugin)
	await _host.switch(info, false)


## The computer driver keeps a trail, a crash puts it back, and it drives on
## from there on its route.
func _check_respawn_computer(plugin: Object) -> void:
	var race := _default_race(true)
	var cpu := race.opponent
	plugin.call("_sim_reset", race)
	for t in 240:
		_tick(plugin, race, CarSim.INPUT_ACCELERATE)
	var trail: Array = cpu.data_of("respawner")["trail"]
	var n := trail.size()
	_expect(n >= 5, "respawner: the computer driver has %d pieces in its trail after 12 seconds" % n)
	if n < 5:
		return
	var entry: Dictionary = trail[n - 4]
	var want: Vector3 = plugin.call("point_of", race, entry)["position"]
	cpu.crash(1)
	for t in 3 * race.state.fps + 2:
		race.state.plugin_bits = 0
		plugin.call("_sim_before_player", race)
		if cpu.crash_state == 0:
			break
		race.step(CarSim.INPUT_ACCELERATE, 0)
		plugin.call("_sim_tick_end", race)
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
		_tick(plugin, race, CarSim.INPUT_ACCELERATE)
	var on := [cpu.crash_state, trail.size() > n - 3, _flat(cpu.position, from) > 2048.0]
	_expect(on == [0, true, true], "respawner: the computer driver drives on after a respawn: %s" % [on])


## The guide points of `race` a respawn can stand on that are off the road,
## looked for at ground height, else under the sky.
static func _respawn_misses(plugin: Object, race: Race) -> Array:
	var misses := []
	for piece in race.map.path.size():
		for step in race.map.guide_points(piece).size():
			var entry := {"piece": piece, "line": piece, "index": step, "y": 0.0, "path": {}}
			var at: Vector3 = plugin.call("point_of", race, entry)["position"]
			if not (_road_at(race, at, 16) or _road_at(race, at, 3000)):
				misses.append("%d(0x%02x) step %d" % [piece, race.map.path[piece].element, step])
	return misses


static func _road_at(race: Race, at: Vector3, y: int) -> bool:
	var under: int = SimPlugins.surface_at(race, Vector3i(int(at.x), y, int(at.z + CarSim.Z_OFFSET)))["surface"]
	return under >= TrackMap.ROAD and under <= TrackMap.ICE


## A place counts only upright with every wheel on road: a wheel on grass or
## a tunnel's ceiling adds none, a banked road does.
func _check_respawn_rule(plugin: Object) -> void:
	var race := _default_race()
	plugin.call("_sim_reset", race)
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
		plugin.call("_sim_tick_end", race)
		sizes.append(trail.size())
	_expect(sizes == [1, 1, 2], "respawner: grass, upside down, banked make the trail %s long (want [1, 1, 2])" % [sizes])
	car.roll = 0.0
	car.position = Vector3(line[1].x, 0, line[1].z - CarSim.Z_OFFSET)
	plugin.call("_sim_tick_end", race)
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
	plugin.call("_sim_tick_end", race)
	_expect(twist >= 0 and trail.size() == 2, "respawner: a loop or corkscrew (piece %d) adds nothing, so a respawn goes before it" % twist)
	var road := []
	for i in twist:
		road.append({"piece": i})
	var before: int = plugin.call("_run_up", race, road, twist - 1)
	var run := 0
	for i in range(before + 1, twist):
		var tiles: Rect2i = race.map.path[i]["tiles"]
		run += maxi(tiles.size.x, tiles.size.y)
	var plain: int = plugin.call("_run_up", race, road, 2)
	_expect(run >= 3 and run <= 4 and plain == 2, "respawner: before a stunt the respawn goes %d tiles back (at least 3), elsewhere none" % run)


## In DEFAULT.TRK's first pipe: a point stands on the pipe's bottom, and a
## spot recorded on its wall keeps the height of the way in.
func _check_respawn_pipe(plugin: Object) -> void:
	var race := _default_race()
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
	var at: Vector3 = plugin.call("point_of", race, {"piece": pipe, "line": pipe, "index": 0, "y": 0.0, "path": {}})["position"]
	var across := floori(at.z + CarSim.Z_OFFSET) if absi(along.x) >= absi(along.z) else floori(at.x)
	_expect(across & 0x3FF == 512, "respawner: a point in a pipe stands on its bottom (%d from the tile's edge)" % (across & 0x3FF))
	plugin.call("_sim_reset", race)
	var car := race.player
	var trail: Array = car.data_of("respawner")["trail"]
	trail.append({"piece": pipe - 1, "line": pipe - 1, "index": 0, "y": 2.0, "path": {}})
	var on_wall := Vector3(tube[0] + tube[1]) / 2.0
	car.guide.piece_now = pipe
	car.guide.point_piece = pipe
	car.guide.point_index = 1
	car.guide.point = tube[1]
	car.position = Vector3(on_wall.x, 121.0, on_wall.z - CarSim.Z_OFFSET)
	plugin.call("_sim_tick_end", race)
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


## Boost pays a bounce as one jump once it settles, and a fall pays nothing.
## A respawn takes back the fills after its point.
func _check_boost_once() -> void:
	var boost: GDScript = load("res://plugins/boost/main.gd")
	var state_class: GDScript = boost.get_script_constant_map()["BoostState"]
	var race := _default_race()
	var car := race.player
	var s: Object = state_class.new()
	var hop := func(st: Object, ticks: int, climb: int) -> void:
		for t in ticks:
			car.on_ground = false
			car.wheels.body.y = (climb * mini(t, ticks - t)) * 64
			boost.call("_jump_tick", st, car, 1)
		car.on_ground = true
		boost.call("_jump_tick", st, car, 1)
	hop.call(s, 20, 4)
	hop.call(s, 20, 4)
	for t in 15:
		boost.call("_jump_tick", s, car, 1)
	_expect(s.get("meter") == 40 * 15 / 4 + 75, "boost: a bounce is one jump (meter %d)" % s.get("meter"))
	var fall: Object = state_class.new()
	hop.call(fall, 30, -4)
	for t in 15:
		boost.call("_jump_tick", fall, car, 1)
	_expect(fall.get("meter") == 0, "boost: a fall pays nothing (meter %d)" % fall.get("meter"))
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
	boost.call("_fill", opts, car, 150)
	var halved: int = opts.get("meter")
	boost.call("_fill", opts, car, 300)
	var paid := [halved, opts.get("meter")]
	_expect(paid == [75, 200], "boost: the payout %% and the full meter: %s" % [paid])
	var plugin: Object = boost.new()
	var state: Object = state_class.new()
	car.on_ground = false
	for t in 30:
		plugin.call("_car_tick", race, car, state)
	car.respawn(car.respawn_point())
	car.on_ground = true
	for t in 30:
		plugin.call("_car_tick", race, car, state)
	_expect(state.get("meter") == 0, "boost: a respawn in the air is no landing (meter %d)" % state.get("meter"))
	if plugin is Node:
		(plugin as Node).free()


## The pad name lists agree, plugin bits are reused, and modified keys keep the
## original's codes.
func _check_input_tables() -> void:
	_expect(InputRouter.PAD_BUTTONS == Controllers.PAD.keys(), "input: PAD_BUTTONS are PAD's keys, in order")
	var names: Array = Controllers.BUTTONS.keys()
	for axis: String in ["leftx", "lefty", "rightx", "righty"]:
		names.append_array([axis + "-", axis + "+"])
	names.append_array(["lefttrigger", "righttrigger"])
	_expect(Controllers.BINDING_NAMES == names, "input: BINDING_NAMES are the buttons, signed axes and triggers")
	var router := InputRouter.new(_game.settings)
	var added := router.add_tick_value("t.a", 3) and router.add_tick_value("t.b", 2)
	var b_slot := router.plugin_actions.find("t.b#0")
	router.remove_tick_value("t.a")
	added = router.add_tick_value("t.c", 3) and added
	var bits := 0
	for i in 3:
		if (5 >> i) & 1 != 0:
			bits |= 1 << router.plugin_actions.find("t.c#%d" % i)
	_expect(added and router.tick_value("t.c", 3, bits) == 5 and router.tick_value("t.b", 2, bits) == 0
		and router.plugin_actions.find("t.b#0") == b_slot and router.plugin_actions.find("t.c#0") < b_slot,
		"input: a removed tick value's bits are reused and each value reads back")
	var first := router.plugin_actions.find("t.c#0")
	var read_before := router.tick_value("t.c", 3, bits)
	router.remove_tick_value("t.c")
	router.add_tick_value("t.d", 1)
	router.add_tick_value("t.c", 3)
	var moved := 0
	for i in 3:
		if (6 >> i) & 1 != 0:
			moved |= 1 << router.plugin_actions.find("t.c#%d" % i)
	_expect(read_before == 5 and router.plugin_actions.find("t.c#0") != first and router.tick_value("t.c", 3, moved) == 6,
		"input: a tick value read after its bits move uses the new bits")
	_expect(PluginInfo._whole("1000000000000000", -1) == 1000000000000000 and PluginInfo._whole("-1000000000000000", 7) == -1000000000000000
		and PluginInfo._whole("12345678901234567", 7) == 7, "plugin.cfg: a quoted whole number may have 16 digits")
	var keys := {}
	for key: Array in [[KEY_ESCAPE, 0, 0], [KEY_C, 0x63, 0], [KEY_C, 0x43, KEY_MASK_SHIFT], [KEY_C, 0x03, KEY_MASK_CTRL]]:
		var event := InputEventKey.new()
		event.pressed = true
		event.keycode = key[0]
		event.unicode = key[1]
		event.shift_pressed = key[2] == KEY_MASK_SHIFT
		event.ctrl_pressed = key[2] == KEY_MASK_CTRL
		keys[key] = router.key_action(event)
	var got := keys.values()
	_expect(got == ["race_escape", "camera_cycle", "camera_cycle", ""], "input: Esc, c and Shift+C act, Ctrl+C does not: %s" % [got])
	router.free()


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


## The results screen's outcome and lines, which split screen's panel reuses.
func _check_evaluation_lines() -> void:
	var t := func(id: String) -> String: return id + "|"
	var outcomes := [EvalScreen.outcome_of(0, 0), EvalScreen.outcome_of(5, 0), EvalScreen.outcome_of(0, 5),
		EvalScreen.outcome_of(5, 3), EvalScreen.outcome_of(5, 5), EvalScreen.outcome_of(5, 9)]
	_expect(outcomes == [2, 0, 1, 1, 0, 0], "evaluation: outcomes %s" % [outcomes])
	var times := EvalScreen.time_texts(t, 20, 1250, 100, "+") + EvalScreen.time_texts(t, 20, 0, 0)
	_expect(times == ["elt| 0:57.50+", "ppt| 0:05.00", "elt|dnf|"], "evaluation: times %s" % [times])
	var stats := {"trav_dist": 100 * 2560, "impact_speed": 0x1500, "top_speed": 0x4000, "jump_count": 3}
	var lines := EvalScreen.stat_texts(t, 100, stats) + EvalScreen.stat_texts(t, 0, {})
	_expect(lines == ["avs| 10mph|", "imp| 21mph|", "top| 64mph|", "jum|  3", "avs|  0mph|", "top|  0mph|"],
		"evaluation: statistics %s" % [lines])


## Controllers.seat_devices follows the routing of race_accelerate.
func _check_seat_devices() -> void:
	var router := InputRouter.new()
	router.route_source("joy6", {"race_accelerate": "other"})
	var pads := Controllers.new(_game, router, _game.settings)
	for id in [5, 6]:
		pads._devices[id] = {}
	var seats: Array = [pads.seat_devices(0), pads.seat_devices(1)]
	_expect(seats == [[5], [6]], "seat devices: [seat 0, seat 1] %s" % [seats])
	router.free()


## A picture's frame without a race to read, for the offset hook's argument.
class StillViews:
	extends PluginViews

	func frame(_keep := true) -> Dictionary:
		return {"time": 1.0}


## The camera_offset filter turns and widens the placed camera; with it gone the
## original's view comes back.
func _check_camera_offset() -> void:
	var view := TrackView.new()
	view.race = _default_race()
	view.views = _game.views
	view.plugins = _host
	view.plugin_views = StillViews.new(view, _host, _game.views)
	view.camera = Camera3D.new()
	root.add_child(view.camera)
	var cam := view.drive_camera
	cam.apply_view()
	cam._placed = true
	var shake := func(offset: Dictionary, _seat: int, _frame: Dictionary) -> Dictionary:
		var out := offset.duplicate()
		out["turn"] = Vector3(0.1, 0.0, 0.0)
		out["widen"] = 1.2
		return out
	_host.add_hook("camera_offset", shake, 0, "test")
	cam.apply_offset()
	var turned := is_equal_approx(view.camera.global_transform.basis.get_euler().x, 0.1)
	var widened := is_equal_approx(view.camera.fov, ShapeMesh.CAMERA_FOV * 1.2)
	_host.remove_hook("camera_offset", shake)
	cam.apply_offset()
	var back := is_equal_approx(view.camera.fov, ShapeMesh.CAMERA_FOV)
	_expect(turned and widened and back, "camera offset: [turned, widened, back] %s" % [[turned, widened, back]])
	view.camera.free()
	view.free()


## A camera_offset filter returning NaN or infinite turn and widen leaves the
## camera's transform, field of view and frustum finite, in both projections.
func _check_camera_offset_hostile() -> void:
	var view := TrackView.new()
	view.race = _default_race()
	view.views = _game.views
	view.plugins = _host
	view.plugin_views = StillViews.new(view, _host, _game.views)
	view.camera = Camera3D.new()
	root.add_child(view.camera)
	var cam := view.drive_camera
	var bad := [
		[Vector3(NAN, 0.0, 0.0), INF],
		[Vector3(INF, NAN, 0.0), NAN],
		[Vector3(0.0, 0.0, 0.1), 1.0e30],
		[Vector3.ZERO, 1.0e-30],
	]
	var finite := true
	for frustum in [false, true]:
		view.race.state.replaying = frustum
		view.replay_stopped = frustum
		cam._widen = DriveCamera.MIN_WIDEN
		cam.apply_view()
		var floor_size := view.camera.size
		var floor_fov := view.camera.fov
		for pair in bad:
			cam._widen = 1.0
			cam.apply_view()
			view.camera.global_transform = Transform3D()
			cam._placed = true
			var hostile := func(offset: Dictionary, _seat: int, _frame: Dictionary) -> Dictionary:
				var out := offset.duplicate()
				out["turn"] = pair[0]
				out["widen"] = pair[1]
				return out
			_host.add_hook("camera_offset", hostile, 0, "test")
			cam.apply_offset()
			_host.remove_hook("camera_offset", hostile)
			var camera := view.camera
			var t := camera.global_transform
			var ok := t.origin.is_finite() and t.basis.x.is_finite() and t.basis.y.is_finite() and t.basis.z.is_finite()
			ok = ok and not is_zero_approx(t.basis.determinant())  # NaN turns leave a zero basis
			if frustum:
				ok = ok and is_finite(camera.size) and camera.frustum_offset.is_finite() and camera.size < 1.0e6
				ok = ok and camera.size >= floor_size
			else:
				ok = ok and is_finite(camera.fov) and camera.fov <= DriveCamera.MAX_FOV
				ok = ok and camera.fov >= floor_fov
			finite = finite and ok
	_expect(finite, "camera offset hostile: transform, fov and frustum finite")
	view.camera.free()
	view.free()


class SubDashboard:
	extends Dashboard


## set_dashboard_base: one owner, its subclass made, gone with its owner.
func _check_dashboard_base() -> void:
	var views := ViewRegistry.new()
	var make := func() -> Dashboard: return SubDashboard.new()
	var first := views.set_dashboard_base(make, "a")
	var second := views.set_dashboard_base(make, "b")
	var made := views._blank_dashboard()
	views.remove_owner("a")
	var gone := views._blank_dashboard() == null
	_expect(first and not second and made is SubDashboard and gone, "dashboard base: [first, second, made, gone] %s" % [[first, second, made, gone]])


## GameFiles.gives: a plugin's layer holds a file in any case; no one else's.
func _check_song_files() -> void:
	var info := _found("quiet_intro")
	var other := _found("boost")
	GameFiles.add_bytes(info, "SKIDTITL.KMS", PackedByteArray([1]))
	var got := [GameFiles.gives(info, "skidtitl.kms"), GameFiles.gives(other, "SKIDTITL.KMS"), GameFiles.gives(info, "SKIDSLCT.KMS")]
	GameFiles.remove_plugin(info)
	got.append(GameFiles.gives(info, "SKIDTITL.KMS"))
	_expect(got == [true, false, false, false], "song files: [own, other's, other file, removed] %s" % [got])


## Circle (pad b) by default: Next camera in a race, Back on the replay panel,
## and the Controls pages see no clash between the two.
func _check_circle() -> void:
	var data: Variant = JSON.parse_string(FileAccess.get_file_as_string(Controllers.DATA))
	var pads: Dictionary = data["default_bindings"] if data is Dictionary else {}
	var input := _game.input
	var first := ""
	for group in ReplayPanel.GROUPS:
		if first == "" and group in ["menu", "camera"]:
			first = group
	var got := [pads.get("camera_cycle", []), "b" in pads.get("menu_back", []), first,
		input.share_context("camera_cycle", "menu_back"), input.share_context("camera_cycle", "race_accelerate")]
	_expect(got == [["b"], true, "menu", false, true], "circle: [camera pads, back on b, replay panel's first group, clash, race] %s" % [got])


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


func _check_cars(plugin: StuntsPlugin, dir: String) -> void:
	_open_game_folder(dir)
	var id := plugin.info.id
	_expect(plugin.copy_car("COUN", "XTST", {"name": "Test car"}), "copy_car COUN to XTST")
	var listed := plugin.cars().filter(func(c: Dictionary) -> bool: return c["id"] == "XTST")
	_expect(listed.size() == 1 and listed[0]["name"] == "Test car" and listed[0]["plugin"] == id,
		"cars() lists XTST as the plugin's: %s" % [listed])
	_expect(not plugin.copy_car("COUN", "XTST"), "copy_car refuses a taken id")
	var gold := CarPaint.add_color(Color(0.85, 0.65, 0.1), id)
	_expect(gold >= CarPaint.FIRST_NEW and CarPaint.add_color(Color(0.85, 0.65, 0.1), id) == gold,
		"add_color gives one new material (%d)" % gold)
	var body := _body_material(plugin, "XTST")
	var changed := plugin.recolor_car("XTST", {body: gold}, "paint", 0)
	_expect(changed > 0 and gold in _body_materials(plugin, "XTST", 0),
		"recolor_car: %d primitives, material %d to %d" % [changed, body, gold])
	var same := plugin.repaint_car("XTST", func(p: Dictionary) -> PackedByteArray: return p["materials"])
	_expect(same == 0, "repaint_car with the same materials changes none (%d)" % same)
	_expect(plugin.repaint_car("NONE", func(p: Dictionary) -> PackedByteArray: return p["materials"]) == -1,
		"repaint_car of a car without a shape: -1")
	_close_game_folder()


## Game.data_dir comes from its screen; one with the game's palette also
## rereads its files when a switch changes the layers.
func _open_game_folder(dir: String) -> void:
	GameFiles.setup(dir)
	var pvs := ResFile.load_file(dir.path_join("SDMAIN.PVS"))
	_game._screen = MenuScreen.new()
	_game._screen.input = _game.input
	root.add_child(_game._screen)
	_game._screen.setup(dir, StuntsData.parse_palette(pvs.chunks["!pal"]))


func _close_game_folder() -> void:
	_game._screen.free()
	_game._screen = null


## The first paint material of car `car`'s body (car0) in paint job 0.
func _body_material(plugin: StuntsPlugin, car: String) -> int:
	var mats := _body_materials(plugin, car, 0)
	return mats[0] if not mats.is_empty() else -1


func _body_materials(plugin: StuntsPlugin, car: String, paint: int) -> PackedByteArray:
	var out := PackedByteArray()
	var res := plugin.game_res("ST%s.P3S" % car)
	if res == null or not res.chunks.has("car0"):
		return out
	for prim: Dictionary in CarPaint.primitives(res.chunks["car0"]):
		if prim["part"] == "paint":
			out.append(prim["materials"][paint])
	return out


func _expect(ok: bool, what: String) -> void:
	print("%s %s" % ["ok" if ok else "FAIL", what])
	if not ok:
		_bad += 1


func _check_on(info: PluginInfo, when: String) -> void:
	var places := _holders(info.id, info.plugin)
	print("%s %s: in %d places" % [info.id, when, places.size()])
	# a data plugin patches files only with a game folder
	var data_only: bool = Array(info.layers).all(func(l: String) -> bool: return l == "data" or l == "sound")
	if places.is_empty() and not (data_only and GameFiles.root == ""):
		print("FAIL %s: found nowhere while on, so the search cannot see it" % info.id)
		_bad += 1


func _off(info: PluginInfo) -> void:
	var plugin := info.plugin
	await _host.switch(info, false)
	var places := _holders(info.id, plugin)
	if info in _host.loaded:
		places.append("PluginHost.loaded")
	if info.plugin != null:
		places.append("PluginInfo.plugin")
	print("%s switched off: %s" % [info.id, "clean" if places.is_empty() else "still in " + ", ".join(places)])
	if not places.is_empty():
		_bad += 1


## Where plugin `id` (or its `plugin` object) is still held.
func _holders(id: String, plugin: Object) -> PackedStringArray:
	var out := PackedStringArray()
	var roots := {"hooks": _host._hooks, "services": _host._services, "sim": _host.sim, "track": _host.track,
			"menu_changes": _host.menu_changes, "views": _game.views, "sounds": _game.sounds, "input": _game.input,
			"CarPaint.color_owners": CarPaint.color_owners, "GameFiles._above": GameFiles._above,
			"GameFiles._below": GameFiles._below, "GameFiles._memory": GameFiles._memory,
			"controllers": _game.controllers}
	var seen := {}
	for name: String in roots:
		_find(roots[name], id, plugin, name, seen, out, 0)
	return out


func _find(v: Variant, id: String, plugin: Object, path: String, seen: Dictionary, out: PackedStringArray, depth: int) -> void:
	if depth > 8 or out.size() >= 20:
		return
	match typeof(v):
		TYPE_STRING, TYPE_STRING_NAME:
			if str(v) == id:
				out.append(path)
		TYPE_CALLABLE:
			var c: Callable = v
			if c.is_valid() and c.get_object() == plugin:
				out.append(path + " (callable)")
		TYPE_ARRAY:
			var a: Array = v
			for i in a.size():
				_find(a[i], id, plugin, "%s[%d]" % [path, i], seen, out, depth + 1)
		TYPE_DICTIONARY:
			var d: Dictionary = v
			for k: Variant in d:
				_find(k, id, plugin, "%s key %s" % [path, str(k)], seen, out, depth + 1)
				_find(d[k], id, plugin, "%s[%s]" % [path, str(k)], seen, out, depth + 1)
		TYPE_OBJECT:
			var o: Object = v
			if o == null or not is_instance_valid(o):
				return
			if o == plugin:
				out.append(path + " (the plugin)")
				return
			if seen.has(o.get_instance_id()) or _skip.any(func(c: Variant) -> bool: return is_instance_of(o, c)):
				return
			seen[o.get_instance_id()] = true
			for p: Dictionary in o.get_property_list():
				if p["usage"] & PROPERTY_USAGE_SCRIPT_VARIABLE:
					_find(o.get(p["name"]), id, plugin, "%s.%s" % [path, p["name"]], seen, out, depth + 1)
