extends HeadlessTool
## Replay corpus check: plays replay files through the port's Race (as TrackView sets up a loaded replay)
## and compares the result with the original's own state, the .BIN dumps of Chocolate Stunts' repldump
## (u16 game_recordedframes, then the raw 0x460-byte GAMESTATE after every update_gamestate).
## Env: RPLS (the replays' zip), BINS (the dumps' zip, NNNN.BIN for NNNN.rpl), COUNT (the first N in name
## order, default all) or NAMES (comma-separated, without extension), SHARD/SHARDS (every SHARDS-th of
## those from SHARD, for parallel runs). One line per replay as it ends: ok, DIFFERS (the first tick whose
## player or opponent position differs, and the end values) or skipped (why).
## PLUGINS: unset, the vanilla race (plugins null); "path", every routine and stage through SimPlugins
## with nothing registered (the plugin path's defaults); "all", or ids comma-separated, those of the
## game's own plugins (res://plugins/) switched on, the others off, with their options' defaults, set up
## as TrackView sets up a race (car_data filter, race options, for_race). The replays are vanilla, so
## any difference is a plugin's (or the plugin path's) change to the race.

const SIZE := 0x460
const TRAV := 316
const FRAME := 320
const PLAYER := 338
const OPPONENT := 546
const END := {"game_frame": [FRAME, 2], "total_finish": [322, 2], "field_144": [324, 2], "p_end_frame": [326, 2],
		"o_end_frame": [328, 2], "penalty": [330, 2], "impact_speed": [332, 2], "top_speed": [334, 2],
		"jump_count": [336, 2], "trav_dist": [TRAV, 4]}


var _host: PluginHost
## The PLUGINS mode: "", "path" or "plugins".
var _mode := ""


func _init() -> void:
	_run.call_deferred()


func _run() -> void:
	var problem := await _setup_plugins(OS.get_environment("PLUGINS"))
	if problem != "":
		print(problem)
		finish(2)
		return
	var dir := OS.get_environment("STUNTS_DIR")
	var rpls := ZIPReader.new()
	var bins := ZIPReader.new()
	if rpls.open(OS.get_environment("RPLS")) != OK or bins.open(OS.get_environment("BINS")) != OK:
		print("cannot open RPLS or BINS")
		finish(2)
		return
	var names: Array = []
	if OS.get_environment("NAMES") != "":
		names = Array(OS.get_environment("NAMES").split(","))
	else:
		for f in rpls.get_files():
			if f.to_lower().ends_with(".rpl"):
				names.append(f.get_basename())
		names.sort()
		if OS.get_environment("COUNT") != "":
			names.resize(mini(int(OS.get_environment("COUNT")), names.size()))
	var shards := maxi(1, int(OS.get_environment("SHARDS")))
	var shard := int(OS.get_environment("SHARD"))
	var pre := ResFile.load_file(dir + "GAME.PRE")
	if pre == null:
		print("no GAME.PRE in STUNTS_DIR")
		finish(2)
		return
	var start_ms := Time.get_ticks_msec()
	var same := 0
	var done := 0
	for i in range(shard, names.size(), shards):
		var name: String = names[i]
		var t0 := Time.get_ticks_msec()
		var result := _check(dir, pre, rpls.read_file(name + ".rpl"), bins.read_file(name.to_upper() + ".BIN"))
		if result.begins_with("ok"):
			same += 1
		done += 1
		print("%s %s (%.1f s)" % [name, result, (Time.get_ticks_msec() - t0) / 1000.0])
	print("%d of %d match, total %.1f s" % [same, done, (Time.get_ticks_msec() - start_ms) / 1000.0])
	finish(0 if same == done else 1)


func _check(dir: String, pre: ResFile, rpl_bytes: PackedByteArray, bin: PackedByteArray) -> String:
	var r := ReplayFile.from_bytes(rpl_bytes)
	if r == null or bin.size() < 2:
		return "skipped: cannot read the replay or its dump"
	var recorded := bin.decode_u16(0)
	if recorded != r.frames or bin.size() != 2 + recorded * SIZE:
		return "skipped: the dump has %d frames, %d bytes; the replay %d frames" % [recorded, bin.size(), r.frames]
	var car := CarData.load_car(StuntsData.car_dir(dir, r.player_car), r.player_car)
	if car == null:
		return "skipped: no car %s" % r.player_car
	var driver: OpponentData = null
	var opp_car: CarData = null
	if r.opponent != 0:
		driver = OpponentData.load_driver(dir, r.opponent)
		opp_car = CarData.load_car(StuntsData.car_dir(dir, r.opponent_car), r.opponent_car)
		if driver == null or opp_car == null:
			return "skipped: no opponent %d in car %s" % [r.opponent, r.opponent_car]
	var map := TrackMap.create(r.track, pre.chunks["wall"], pre.chunks["plan"])
	# the dumps were made with the original's default sound driver, the PC speaker
	map.vm.set_penalty_route_word(LegacyLayout.penalty_route_word(dir, r.player_car, r.opponent_car if r.opponent != 0 else "", "pc"))
	if _mode == "plugins":
		_host.use_race_options({}, self)
		car = _host.sim.filter_car(car, r.player_car, "player")
		if opp_car != null:
			opp_car = _host.sim.filter_car(opp_car, r.opponent_car, "opponent")
	var race := Race.new(map, car, driver, opp_car)
	if _mode == "path":
		race.set_plugins(SimPlugins.new(SimRegistry.new()))
	elif _mode == "plugins":
		race.set_plugins(_host.sim.for_race())
	race.state.fps = r.fps
	race.state.replaying = true
	race.rpl = r.inputs
	race.player.automatic = r.player_transmission != 0
	# TrackView._reset_car: 210 units behind the start tile's centre, 36 to the left, waiting there
	var col := 15
	var row := 15
	var angle := 512
	for rr in Track.SIZE:
		for c in Track.SIZE:
			var id := map.item_at(c, rr)
			if TrackMap.START_ELEMENTS.has(id):
				col = c
				row = rr
				angle = TrackMap.START_ELEMENTS[id]
	var heading := angle * TAU / 1024.0
	var fwd := Vector3(sin(heading), 0.0, cos(heading))
	var left := Vector3(cos(heading), 0.0, -sin(heading))
	var center := Vector3((col + 0.5) * 1024.0, 0.0, (row + 0.5) * 1024.0 - CarSim.Z_OFFSET)
	race.start_waiting(center - fwd * 210.0 + left * 36.0, heading)
	race.camera.start_game()
	var first := -1
	var first_what := ""
	for t in recorded:
		race.step_replay()
		if first < 0:
			var at := 2 + t * SIZE
			var what := _pos_diff(bin, at + PLAYER, race.player, "player")
			if what == "" and race.opponent != null:
				what = _pos_diff(bin, at + OPPONENT, race.opponent, "opponent")
			if what != "":
				first = t
				first_what = what
	var last := 2 + (recorded - 1) * SIZE
	var ends: Array = []
	for field in END:
		var off: int = END[field][0]
		var want: int = bin.decode_s32(last + off) if END[field][1] == 4 else bin.decode_u16(last + off)
		var got: int = race.state.game_frame if field == "game_frame" else int(race.state.get(field))
		if END[field][1] == 2:
			got &= 0xFFFF
		if got != want:
			ends.append("%s %d (original %d)" % [field, got, want])
	var info := "%s %s opp %d, %d fps, %d ticks" % [r.track_name, r.player_car, r.opponent, r.fps, recorded]
	if first < 0 and ends.is_empty():
		return "ok: " + info
	var out := "DIFFERS: " + info
	if first >= 0:
		out += "; first position difference after tick %d (game_frame %d): %s" % [first + 1, bin.decode_u16(2 + first * SIZE + FRAME), first_what]
	if not ends.is_empty():
		out += "; at the end: " + ", ".join(ends)
	return out


func _pos_diff(bin: PackedByteArray, at: int, sim: CarSim, who: String) -> String:
	var want := Vector3i(bin.decode_s32(at), bin.decode_s32(at + 4), bin.decode_s32(at + 8))
	var got := Vector3i(sim.wheels.body)
	return "" if got == want else "%s %s (original %s)" % [who, str(got), str(want)]


## PLUGINS's set up (see the header): "" when it is, else why not.
func _setup_plugins(which: String) -> String:
	if which == "":
		return ""
	if which == "path":
		_mode = "path"
		print("plugins: the plugin path, nothing registered")
		return ""
	_mode = "plugins"
	var game := Game.new()
	game.settings.path = ""
	game.input = InputRouter.new(game.settings)
	root.add_child(game.input)
	game.sounds.game = game
	ViewRegistry.current = game.views
	_host = PluginHost.new(game, game.settings)
	game.plugins = _host
	_host.use_temp_data()
	_host.discover(PackedStringArray())
	_host.load_enabled()
	game.input.host = _host
	var ids := PackedStringArray()
	for info in _host.found:
		ids.append(info.id)
	var wanted := ids if which == "all" else which.split(",", false)
	for id in wanted:
		if not ids.has(id):
			return "PLUGINS: no plugin %s in res://plugins/ (%s)" % [id, ", ".join(ids)]
	for info in _host.found:
		var on := wanted.has(info.id)
		if (info.plugin != null) != on:
			await _host.switch(info, on)
		if on and (info.plugin == null or not info.failed.is_empty()):
			return "%s: does not load (%s)" % [info.id, info.failed if info.failed != "" else info.skipped]
	var on_ids := PackedStringArray()
	for info in _host.found:
		if info.plugin != null:
			on_ids.append(info.id)
	print("plugins on: %s; the race's: %s" % [", ".join(on_ids), "plugins" if _host.sim.for_race() != null else "vanilla (none changes it)"])
	return ""
