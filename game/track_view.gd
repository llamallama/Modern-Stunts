class_name TrackView
extends Node3D
## A race's scene: run_game's 20 ticks per second, drawn interpolated between
## ticks; the debug views fly a free camera. Picture helpers are in game/view/.

const TILE := TrackScenery.TILE
## Keys that give the keyboard buffer no character.
const MODIFIER_KEYS: Array[Key] = [KEY_SHIFT, KEY_CTRL, KEY_ALT, KEY_META, KEY_CAPSLOCK, KEY_NUMLOCK, KEY_SCROLLLOCK]
const CAMERA_KEYS := {"camera_cycle": "c", "camera_dashboard": "d", "camera_follow": "t", "camera_1": "1", "camera_2": "2", "camera_3": "3", "camera_4": "4"}

var data: StuntsData
var data_dir := ""
var track: Track
var meshes: ShapeMesh  # cars, crash pieces, colours
var track_meshes: TrackMesh  # every track shape: roads, scenery, signs
var camera: Camera3D
## The race this view draws; a seat view shares its leader's.
var race: Race
## The car this view belongs to: race.cars[seat].
var sim: CarSim
var dashboard: Dashboard
var game_frame := 0

## Set by Game before the race starts; without Game a default ViewRegistry and
## no plugins or sound tables.
var views: ViewRegistry
var plugins: PluginHost
var sounds: SoundRegistry
var plugin_views: PluginViews
var scenery: TrackScenery
var free_camera := FreeCamera.new()
var drive_camera := DriveCamera.new(self)
var car_view: CarView
var opponent_view: CarView
var hud: Hud
var _truck := StartTruck.new()
var _debris: DebrisView
var _sky: SkyView
var _world_env: WorldEnvironment
var _lighting: RaceLighting
## Draws the cars and plugins' samples once as the view loads; then freed.
var warm_up: ShaderWarmUp
## The last tick whose sound events went to plugins (SoundRegistry.after_tick).
var _sounds_tick := -1

## Drive mode, else a debug view; _free: the free camera on in it (F, debug).
var _drive := false
var _free := false
## Seconds not stepped yet.
var _accum := 0.0
## The sound's tick_clock when last read; -1 makes the next read start afresh.
var _clock_seen := -1
## Each car's pose the tick before, to interpolate; _prev_body is frame.c's
## car_posWorld1 >> 6.
var _prev_pos: Array[Vector3] = [Vector3.ZERO, Vector3.ZERO]
var _prev_body: Array[Vector3] = [Vector3.ZERO, Vector3.ZERO]
var _prev_basis: Array[Basis] = [Basis.IDENTITY, Basis.IDENTITY]
var _start_place := PackedFloat64Array()
## --drive-shots steps the sim itself.
var _scripted := false
var _recorder := DriveRecorder.new()
var _sound_player := SoundPlayer.new()
var _flag_cache := {}
## Set by Game: the flags in place of the command line's; from_menu makes Esc
## leave the race (left_race).
var launch_flags := {}
var from_menu := false
## Game's sound; without it (debug flags) the race makes its own.
var sound: SoundBackend
## Left (from_menu): nothing runs, the last picture stays.
var halted := false
## Left with Esc (update_crash_state(4), for the replay panel), not at its end.
var escaped := false
var replay: ReplayFile
## In place of --track's file (a replay's track).
var track_data: Track
## Load REPLAY: what the replay before leaves (_carry).
var replay_carry := {}
## run_game with idle_expired: plays at once, no panel or dashboard, cars heard,
## until kb_get_char, get_kb_or_joy_flags or the end (byte_449DA).
var demo := false
var demo_camera := 0
## Replay mode: is_in_replay, byte_449E6 3 (fast), elapsed_time2 (the sim
## catches up), game_recordedframes, replaybar_toggle, byte_449DA (ended).
var replay_stopped := true
var replay_fast := false
var replay_target := 0
var replay_recorded := 0
## The sim and track plugins this race runs with, as its replay's sidecar names.
var race_plugins := {}
## Their race-changing option values, as its replay's sidecar records them.
var race_options := {}
## Null for a track without plugin pieces; with them times go in the .HIX.
var piece_map: PieceMap
var replaybar_toggle := true
var replay_ended := false
## A drive held at an earlier tick, as a stopped replay with no panel.
var rewinding := false
## Stopped to ask "rbf", the replay buffer full (byte_46467).
var buffer_full := false
## Stopped, the original draws only after a shortcut key or a jump (loop_game(3)
## waits for input).
var replay_redraw := false
## Drawing the timer recolours FONTLED to dialog_fnt_colour; until then the
## replay panel's LED times keep the file's colour.
var fontled_recoloured := false

## Game's, else one of its own.
var router: InputRouter
## Seat views (add_seat_view): leader steps the race, null on the leader; seat
## 0 the player's car, 1 the opponent's. A race container sets shares_window.
var leader: TrackView
var follower: TrackView
var seat := 0
var shares_window := false
## The size --window asked for (debug), else zero; captures wait for it.
var asked_window_size := Vector2i.ZERO
## Plugin action -> DriveCamera.key code.
var seat_keys := {}
var _own_rig: CameraRig
var _follow_other := false
## The 2D layers set_drawn(false) hid, shown again by set_drawn(true).
var _hidden_layers: Array[CanvasLayer] = []

## The race's CameraRig, or a seat view's own.
var rig: CameraRig:
	get:
		return _own_rig if _own_rig != null else (race.camera if race != null else null)

signal left_race


func _ready() -> void:
	var flags := _flags()
	var dir := LaunchFlags.data_dir(flags)
	if dir.is_empty() or dir == "true" or not FileAccess.file_exists(dir.path_join("GAME1.P3S")):
		push_error("Give the original Stunts game folder: stunts/ beside the game, --data-dir=PATH or env STUNTS_DIR.")
		set_process(false)  # quit waits for the frame's end; nothing was built
		set_process_unhandled_input(false)
		get_tree().quit(1)
		return
	data_dir = dir
	if router == null:
		router = InputRouter.new()
		add_child(router)
	if leader == null:
		router.device_pressed.connect(_device_action)
	else:
		set_process_unhandled_input(false)  # the leader takes the keys
	if Debug.ENABLED and flags.has("window") and leader == null:
		var size: PackedStringArray = str(flags["window"]).split("x")
		if size.size() == 2 and size[0].is_valid_int() and size[1].is_valid_int() \
				and int(size[0]) > 0 and int(size[1]) > 0:
			get_window().mode = Window.MODE_WINDOWED
			asked_window_size = Vector2i(int(size[0]), int(size[1]))
			get_window().size = asked_window_size
	data = StuntsData.load_dir(dir) if leader == null else leader.data
	if views == null:
		views = ViewRegistry.new()
	# a seat view's only plugin hook is seat_frame
	plugin_views = PluginViews.new(self, plugins, views)
	scenery = views.make("track_scenery", [self]) as TrackScenery
	scenery.models = views
	car_view = views.make("car_view", [self, 0]) as CarView
	hud = views.make("hud", [self]) as Hud
	_debris = views.make("debris_view", [self]) as DebrisView
	if replay != null:
		track_data = replay.track
	if leader != null:
		track = leader.track
	else:
		track = track_data if track_data != null else Track.load_file(flags.get("track", dir.path_join("DEFAULT.TRK")))
	# a seat view's own renderers: a shading stage is compiled per view
	meshes = views.make("shape_mesh", [data]) as ShapeMesh
	track_meshes = views.make("track_mesh", [data]) as TrackMesh
	scenery.setup(track, track_meshes)
	if leader != null:
		piece_map = leader.piece_map
	else:
		piece_map = PieceMap.create(plugins.track, track) if plugins != null else null
	scenery.pieces = piece_map

	var env := WorldEnvironment.new()
	_world_env = env
	_lighting = views.make("lighting", [self]) as RaceLighting
	env.environment = _lighting.environment(meshes.material_color(MaterialColors.SKY))
	add_child(env)

	scenery.build()
	if flags.has("labels"):
		scenery.build_labels()

	camera = Camera3D.new()
	camera.fov = ShapeMesh.CAMERA_FOV
	camera.near = float(flags.get("near", 0.5)) if Debug.ENABLED else 0.5  # drive views reset it
	camera.far = 1500.0
	camera.cull_mask &= ~ViewRegistry.layer_bit(ViewRegistry.LAYER_WARM_UP)
	add_child(camera)
	warm_up = ShaderWarmUp.new(camera.get_world_3d())
	add_child(warm_up)
	free_camera.camera = camera
	_sky = views.make("sky_view", [self]) as SkyView
	if not _lighting.own_sky():
		_sky.build(_world_env, flags)
	_apply_shading()
	views.shading_changed.connect(_apply_shading)
	free_camera.build_help(self)
	free_camera.set_pose(Vector3(15 * TILE, 12, 3 * TILE), 0.0, -0.5)
	if flags.has("labels"):
		free_camera.set_pose(Vector3(14 * TILE, 200, -14 * TILE), 0.0, -PI / 2)
	if not (flags.has("labels") or flags.has("free") or flags.has("cams") or flags.has("sequence") or flags.has("gallery")):
		_setup_drive(dir, flags.get("car", "COUN"))
	_lighting.finish(self, _world_env)
	if _drive:
		warm_up.draw(_car_nodes())
	else:
		warm_up.queue_free()
	if Debug.ENABLED and flags.has("out"):
		free_camera.help.visible = false
	if Debug.ENABLED and flags.has("gallery"):
		await Gallery.new().run(self, flags["gallery"])
		return
	if _drive and flags.has("drive-shots"):
		var shot: bool = await _drive_shots(flags)
		get_tree().quit(0 if shot else 1)
		return
	if flags.has("sequence"):
		await DebugCaptures.sequence(self, flags["sequence"], asked_window_size)
		get_tree().quit()
	elif flags.has("cams"):
		if flags["cams"] is String and flags.get("out") is String:
			await DebugCaptures.cams(self, flags["cams"], flags["out"], asked_window_size)
			get_tree().quit()
		else:
			push_error("--cams needs a list of cameras and --out=DIR.")
			get_tree().quit(1)


## --drive-shots (debug): fixed input, drive_NN.png at each tick; --crash-at.
## False when its flags are missing.
func _drive_shots(flags: Dictionary) -> bool:
	_scripted = true  # the frame loop must not step the sim with live keys
	if asked_window_size != Vector2i.ZERO:
		await DebugCaptures.wait_for_size(self, asked_window_size)
	if not flags.get("out") is String or not flags.get("drive-shots") is String:
		push_error("--drive-shots needs a list of ticks and --out=DIR.")
		return false
	DirAccess.make_dir_recursive_absolute(flags["out"])
	var done := 0
	var input := int(flags.get("input", "1"))
	var shots: PackedStringArray = flags["drive-shots"].split(",")
	for i in shots.size():
		while done < int(shots[i]):
			_remember_pose()
			race.step(input)
			_after_step()
			if Debug.ENABLED and flags.has("crash-at") and done == int(flags["crash-at"]):
				sim.crash(int(flags.get("crash-kind", "1")), "debug")
			game_frame += 1
			done += 1
		_accum = 0.0
		_update_drive_view(1.0)
		(await DebugCaptures.picture(self)).save_png("%s/drive_%02d.png" % [flags["out"], i])
	return true


## Game's launch_flags, else the command line's, parsed once.
func _flags() -> Dictionary:
	if _flag_cache.is_empty():
		_flag_cache = launch_flags if not launch_flags.is_empty() else LaunchFlags.parse(_recorder)
	return _flag_cache


## A second player drives the opponent's car (the opponent menu's own entry);
## known before the race is made, then Race.human_opponent.
func human_opponent() -> bool:
	var flags := _flags()
	return flags.has("human-opponent") and int(flags.get("opponent", 0)) > 0


func _rec_event(code: String) -> void:
	if leader != null:
		return
	if Debug.ENABLED and _flags().has("record"):
		_recorder.add_event(code)


func _rec_save() -> void:
	if leader != null:
		return
	var flags := _flags()
	if not (Debug.ENABLED and flags.has("record")) or _recorder.replaying:
		return
	_recorder.save(flags)


func _exit_tree() -> void:
	_rec_save()
	if plugins != null:
		plugins.end_race_options(self)
	_sound_player.stop()


func _notification(what: int) -> void:
	if what == NOTIFICATION_WM_CLOSE_REQUEST or what == NOTIFICATION_PREDELETE:
		_rec_save()


## A drive's race options: the settings', with the .TRX's values for the track
## pieces' plugins in place of theirs.
func _start_options(piece_plugins: Dictionary) -> Dictionary:
	var ids := plugins.sim_plugin_versions()
	ids.merge(piece_plugins)
	var values := plugins.option_values_of(ids)
	for id: String in piece_plugins:
		var info := plugins.info_of(id)
		var recorded: Dictionary = track.options.get(id, {}) if track != null else {}
		for key: String in recorded:
			var spec := info.option_spec(key) if info != null else {}
			if values.has(id) and (values[id] as Dictionary).has(key) and PluginInfo.takes_value(spec, recorded[key]):
				values[id][key] = recorded[key]
	return values


func _setup_drive(dir: String, car_id: String) -> void:
	if leader != null:
		_setup_second(dir, car_id)
		return
	var car_dir := StuntsData.car_dir(dir, car_id)
	var car := CarData.load_car(car_dir, car_id)
	var shape := StuntsData.load_car_shape(car_dir, car_id)
	if car == null or shape == null:
		push_warning("Cannot load car %s" % car_id)
		return
	var pre := ResFile.load_file(dir.path_join("GAME.PRE"))
	if pre == null or not pre.chunks.has("wall") or not pre.chunks.has("plan"):
		push_error("GAME.PRE has no wall and plan chunks: cannot start a race")
		return
	var map := TrackMap.create(track, pre.chunks["wall"], pre.chunks["plan"])
	map.pieces = piece_map
	var flags := _flags()
	# the opponent menu's driver N (or --opponent=N, debug) from OPPn, in
	# --opp-car's car, by default the player's
	var driver: OpponentData = null
	var opp_id := _opponent_car_id(flags, car_id)
	var opp_dir := StuntsData.car_dir(dir, opp_id)
	var opp_car: CarData = null
	var opp_shape: StuntsShape = null
	if (Debug.ENABLED or from_menu) and flags.has("opponent") and int(flags["opponent"]) > 0:
		driver = OpponentData.load_driver(dir, int(flags["opponent"]))
		opp_car = CarData.load_car(opp_dir, opp_id)
		opp_shape = StuntsData.load_car_shape(opp_dir, opp_id)  # its own copy: the wheels rewrite it
		if driver == null or opp_car == null or opp_shape == null:
			push_warning("Cannot load opponent %s in car %s" % [flags["opponent"], opp_id])
			driver = null
	var piece_plugins := piece_map.plugin_versions(plugins) if piece_map != null else {}
	if plugins != null:
		# the race's options stand in for the settings while it lasts, Restart
		# included
		plugins.use_race_options({}, self)
		plugins.use_race_options(replay.options if replay != null else _start_options(piece_plugins), self)
		# the plugins' car_data filter
		car = plugins.sim.filter_car(car, car_id, "player")
		if opp_car != null:
			opp_car = plugins.sim.filter_car(opp_car, opp_id, "opponent")
	race = Race.new(map, car, driver, opp_car)
	race.human_opponent = human_opponent()
	if plugins != null:
		race.set_plugins(plugins.sim.for_race())
		prepare_rewinds()
		race_plugins = plugins.sim_plugin_versions()
		race_plugins.merge(piece_plugins)
		race_options = plugins.option_values_of(race_plugins)
	sim = race.player
	if map != null:
		# the word detect_penalty reads past a path's end (AdLib driver layout)
		map.vm.set_penalty_route_word(LegacyLayout.penalty_route_word(dir, car_id, opp_id if driver != null else "", "ad"))
	if replay != null:
		# run_game with game_recordedframes: the file's framespersec and td16
		race.state.fps = replay.fps
		race.state.replaying = true
		race.rpl = replay.inputs
		if race.plugins != null and router != null:
			race.rpl_bits = replay.bits_for(router)  # the sidecar's plugin actions by name
		replay_recorded = replay.frames
	# game_playermaterial and game_playertransmission (1 automatic)
	var paint := int(flags.get("paint", "0"))
	sim.automatic = str(flags.get("transmission", "1")) != "0"
	# the AI's car is always automatic (init_game_state); a player picks theirs
	if race.opponent != null and race.opponent.human:
		race.opponent.automatic = str(flags.get("opp-transmission", "1")) != "0"
	if sound != null:
		race.sound = sound
	elif not from_menu and not _flags().has("out"):  # captures stay silent
		race.sound = Sound.new(dir, Sound.NATIVE, false, str(_flags().get("sound", "ad")))
		if race.sound.ok:
			_sound_player.build(self, race.sound)
	if map != null:
		_build_race_drawings(map)
	_setup_car(car_view, 0, shape, paint)
	if race.opponent != null:
		opponent_view = views.make("car_view", [self, 1]) as CarView
		# game_opponentmaterial, else game_playermaterial xor 1
		var opp_paint := _opponent_paint(flags, paint, opp_shape)
		_setup_car(opponent_view, 1, opp_shape, opp_paint)
		_debris.load_car_pieces(1, opp_dir, opp_id, meshes, opp_paint)
	# cameramode 0 with the dashboard at every race start
	drive_camera.set_mode(0)
	if flags.get("place") is String:
		_start_place = flags["place"].split_floats(",")
	_debris.load_car_pieces(0, car_dir, car_id, meshes, paint)
	dashboard = views.make("dashboard", [car_dir, car_id, car]) as Dashboard
	hud.build()
	drive_camera.apply_view()
	_load_crack(pre)
	_drive = true
	_reset_car(true)
	if replay != null:
		# run_game's replay branch: no dashboard, mode 0, restore_gamestate(0),
		# then run silently to its end, where it stands stopped
		race.camera.dashboard_on = false
		drive_camera.set_mode(0)
		replay_stopped = true
		if demo:
			# run_game's idle branch: the next camera mode, is_in_replay 0
			race.camera.mode = demo_camera
			drive_camera.set_mode(demo_camera)
			replay_stopped = false
		else:
			if race.sound != null:
				race.sound.set_stopped(true)
			if replay_carry.is_empty():
				_replay_catch_up(replay_recorded)
			else:
				_carry(replay_carry)
	plugin_views.scene_ready()
	_update_drive_view(1.0)
	free_camera.help.visible = false


## --opp-car's car id, by default the player's.
static func _opponent_car_id(flags: Dictionary, car_id: String) -> String:
	var opp_id := str(flags.get("opp-car", car_id))
	return car_id if opp_id == "" else opp_id


## game_opponentmaterial, else game_playermaterial xor 1.
func _opponent_paint(flags: Dictionary, paint: int, opp_shape: StuntsShape) -> int:
	var opp_paint := int(flags["opp-paint"]) if flags.has("opp-paint") else (paint ^ 1 if opp_shape.num_paints > 1 else 0)
	return 0 if opp_paint >= opp_shape.num_paints else opp_paint


func _load_crack(pre: ResFile) -> void:
	if pre != null and pre.chunks.has("crak") and pre.chunks.has("cinf"):
		hud.crack = WindscreenCrack.parse(pre.chunks["crak"], pre.chunks["cinf"])


func _build_race_drawings(map: TrackMap) -> void:
	scenery.build_signs(map.signs)
	_debris.build(self)
	_truck.build(self, data, race, meshes)


## A seat view: the leader's race from car `seat`, with its own cars, debris,
## truck, dashboard and Hud.
func _setup_second(dir: String, car_id: String) -> void:
	race = leader.race
	sim = race.cars[seat]
	_own_rig = CameraRig.new()
	_own_rig.source = race.camera
	var flags := _flags()
	var opp_id := _opponent_car_id(flags, car_id)
	var car_dir := StuntsData.car_dir(dir, car_id)
	var opp_dir := StuntsData.car_dir(dir, opp_id)
	var shape := StuntsData.load_car_shape(car_dir, car_id)
	var opp_shape := StuntsData.load_car_shape(opp_dir, opp_id)
	if shape == null or opp_shape == null or race.opponent == null:
		push_warning("Cannot load the cars of the second view")
		return
	var pre := ResFile.load_file(dir.path_join("GAME.PRE"))
	var paint := int(flags.get("paint", "0"))
	if race.map != null:
		_build_race_drawings(race.map)
	_setup_car(car_view, 0, shape, paint)
	opponent_view = views.make("car_view", [self, 1]) as CarView
	var opp_paint := _opponent_paint(flags, paint, opp_shape)
	_setup_car(opponent_view, 1, opp_shape, opp_paint)
	_debris.load_car_pieces(0, car_dir, car_id, meshes, paint)
	_debris.load_car_pieces(1, opp_dir, opp_id, meshes, opp_paint)
	var seat_dir := opp_dir if seat == 1 else car_dir
	var seat_id := opp_id if seat == 1 else car_id
	dashboard = views.make("dashboard", [seat_dir, seat_id, sim.car]) as Dashboard
	hud.build()
	_load_crack(pre)
	_drive = true
	_second_reset()
	if replay != null:
		rig.dashboard_on = false
		drive_camera.set_mode(demo_camera if demo else 0)
	plugin_views.scene_ready()
	_update_drive_view(1.0)
	free_camera.help.visible = false


## At the leader's (re)start: camera settings as at a race start, not following.
func _second_reset() -> void:
	_remember_pose()
	_accum = 0.0
	game_frame = 0
	rig.start_game()
	_follow_other = false
	drive_camera.set_mode(rig.mode)


## Load REPLAY (loc_2450A) keeps run_game going: the replay before's globals
## (cameras, replay bar, following, LED colour) stay.
func _carry(c: Dictionary) -> void:
	race.camera.mode = c["mode"]
	race.camera.distance = c["distance"]
	race.camera.azimuth = c["azimuth"]
	race.camera.elevation = c["elevation"]
	race.camera.path_height = c["path_height"]
	drive_camera.set_mode(race.camera.mode)
	var cam := drive_camera.plugin_camera_index(str(c.get("plugin_camera", "")))
	if cam >= 0:
		drive_camera.set_plugin_camera(cam)
	replaybar_toggle = c["replaybar"]
	fontled_recoloured = c["fontled"]
	# followOpponentFlag stays, if there is an opponent to follow
	race.state.follow_opponent = c["follow"] and race.opponent != null


func replay_globals() -> Dictionary:
	return {"mode": race.camera.mode, "distance": race.camera.distance, "azimuth": race.camera.azimuth,
		"elevation": race.camera.elevation, "path_height": race.camera.path_height,
		"replaybar": replaybar_toggle, "fontled": fontled_recoloured,
		"follow": race.state.follow_opponent, "plugin_camera": drive_camera.plugin_camera_id()}


## 210 behind the start tile's centre and 36 to the left, as the original;
## without `intro` it waits at the line (init_game_state, no truck).
func _reset_car(intro := false, sound := true) -> void:
	var pose := TrackMap.start_pose(scenery.item_at)
	if _start_place.size() == 3:
		# --place: racing there at once
		race.place(Vector3(_start_place[0] * 1024.0, 0.0, _start_place[1] * 1024.0 - CarSim.Z_OFFSET), -deg_to_rad(_start_place[2]))
	elif intro and race.map != null and replay == null and not (Debug.ENABLED and _flags().has("no-intro")):
		race.begin_intro(pose[0], pose[1])
	else:
		race.start_waiting(pose[0], pose[1])
	_sounds_tick = -1
	if follower != null:
		follower._second_reset()
	if replay == null and not race.state.replaying:
		race.clear_recording()  # init_game_state(-1)
	_remember_pose()
	_restart_clock()
	game_frame = 0
	race.camera.start_game()
	if Debug.ENABLED:
		race.camera.mode = clampi(int(_flags().get("camera", "0")), 0, 3)
		race.camera.dashboard_on = _flags().get("dash", "1") != "0"
	drive_camera.set_mode(race.camera.mode)
	if race.sound != null and sound:
		race.sound.begin_race(race)


## car_posWorld1 >> 6, original axes.
static func _car_body(car: CarSim) -> Vector3:
	return (car.wheels.body / 64.0).floor()


## The other car while following it (key T), else this view's own.
func followed() -> CarSim:
	if race == null or not following_other():
		return sim
	return race.cars[1 - seat]


func followed_index() -> int:
	return 1 - seat if race != null and following_other() else seat


## followOpponentFlag for the leader; a seat view keeps its own.
func following_other() -> bool:
	if race == null or race.opponent == null:
		return false
	return _follow_other if leader != null else race.state.follow_opponent


func set_following_other(on: bool) -> void:
	if leader != null:
		_follow_other = on
	elif race != null:
		race.state.follow_opponent = on


## Sharing the window, the panel lies over the pictures instead.
func panel_rows() -> bool:
	return not shares_window and replay_bar_enabled()


## Call on the race's own view once its race is made; `keys`: plugin action ->
## DriveCamera.key code. Null without an opponent.
func add_seat_view(seat_no: int, keys: Dictionary, parent: Node) -> TrackView:
	if leader != null or race == null or race.opponent == null or seat_no != 1:
		return null
	var view: TrackView = (load("res://track_view.tscn") as PackedScene).instantiate()
	view.launch_flags = _flags()
	view.views = views
	view.plugins = plugins
	view.sounds = sounds
	view.router = router
	view.from_menu = from_menu
	view.replay = replay
	view.track_data = track_data
	view.demo = demo
	view.demo_camera = demo_camera
	view.leader = self
	view.seat = seat_no
	view.shares_window = true
	view.seat_keys = keys
	parent.add_child(view)
	follower = view
	return view


## The plugins' shading stage (ViewRegistry.shading) on this view's drawings.
func _apply_shading() -> void:
	track_meshes.set_shading(views.shading, seat)
	track_meshes.set_surface(views.track_surface, seat)
	scenery.decals.set_surface(views.track_surface, seat)
	meshes.set_shading(views.shading, seat)
	_sky.set_shading(views.shading, views.track_surface)


## Car `index` (0 the player) drawn on its own render layer.
func _setup_car(view: CarView, index: int, shape: StuntsShape, paint: int) -> void:
	view.setup(self, shape, meshes, paint)
	ViewRegistry.put_on_layer(view.node, ViewRegistry.LAYER_CAR + index)


func _car_nodes() -> Array[Node3D]:
	var nodes: Array[Node3D] = [car_view.node]
	if opponent_view != null:
		nodes.append(opponent_view.node)
	return nodes


## The crash pieces and the start truck shown now (LAYER_MOVING).
func moving_drawings() -> Array[Node3D]:
	var out: Array[Node3D] = _debris.shown()
	if _truck.shown():
		out.append(_truck.node)
	return out


## car_posWorld1 >> 6 interpolated by `alpha`, original units and axes.
func car_body_at(i: int, alpha: float) -> Vector3:
	return _prev_body[i].lerp(_car_body(race.cars[i]), alpha)


## Before a tick or after a jump; the seat view's too.
func _remember_pose() -> void:
	for i in race.cars.size():
		var car := race.cars[i]
		_prev_pos[i] = car.position
		_prev_body[i] = _car_body(car)
		_prev_basis[i] = car.body_basis()
	if follower != null:
		follower._remember_pose()


## After every sim tick; a teleport (the start sequence's end) cuts the camera.
func _after_step() -> void:
	if sounds != null and race.state.game_frame != _sounds_tick:
		# silent, as the cars are, while is_in_replay
		_sounds_tick = race.state.game_frame
		sounds.after_tick(race, race.state.replaying and replay_stopped)
	if race.clock_restarted:
		race.clock_restarted = false
		drive_camera.fresh = true
		if follower != null:
			follower.drive_camera.fresh = true
	if race.teleported:
		race.teleported = false
		_remember_pose()
		drive_camera.refresh_pose(true)
		if follower != null:
			follower.drive_camera.refresh_pose(true)
	else:
		drive_camera.refresh_pose(false)
		if follower != null:
			follower.drive_camera.refresh_pose(false)


## get_kb_or_joy_flags: arrows, Space 0x10 and Enter 0x20 by default.
func _keyboard_input() -> int:
	return router.race_input()


func _process_drive(delta: float) -> void:
	if demo:
		# loc_2217D: a held key or mouse button, or the replay's end
		if _keyboard_input() != 0 or router.pointer_buttons() != 0 or replay_ended:
			_end_demo()
			return
	if race.state.replaying:
		_process_replay(delta)
		return
	var input := _keyboard_input()
	var tick := 1.0 / race.state.fps
	var due := _ticks_due(delta, tick)
	if _recorder.replaying and _recorder.tick >= _recorder.replay_inputs.size():
		_recorder.replay_end_frames += 1
		if _recorder.replay_end_frames > 20:  # a moment of the last picture
			get_tree().quit()
		_restart_clock()
		due = 0
	while due > 0:
		due -= 1
		var tick_input := input
		var tick_bits := router.tick_plugin_bits
		if _recorder.replaying:
			if _recorder.tick >= _recorder.replay_inputs.size():
				break
			tick_input = _recorder.replay_inputs[_recorder.tick]
			tick_bits = _recorder.replay_bits[_recorder.tick]
			for code in _recorder.replay_events.get(_recorder.tick, ""):
				if _free:
					continue
				if code == "r":
					_reset_car()
					due = 0  # this tick runs on the fresh race; the rest wait
				elif code == "s":
					race.skip_intro()
					_after_step()
				else:
					drive_camera.key(code)
		else:
			tick_input = router.tick_input(input, race)
			tick_bits = router.tick_plugin_bits
			if Debug.ENABLED and _flags().has("record"):
				_recorder.add_input(tick_input, tick_bits)
				if _recorder.tick % 20 == 19:
					_rec_save()
		_recorder.tick += 1
		var intro := race.state.intro_active
		if intro or race.state.input_mode != 0 or race.starts_race(tick_input, tick_bits):
			# replay_unk2: the tick's input into the replay buffer, 0 in the intro
			var r := race.record(0 if intro else tick_input, 0 if intro else tick_bits)
			if r == 1:
				_restart_clock()
				if from_menu:
					# byte_46467: run_game asks "rbf" before the next tick
					buffer_full = true
					halted = true
					if race.sound != null:
						race.sound.set_stopped(true)
					_update_drive_view(1.0)
					left_race.emit()
					return
				break
			if r == 2 and from_menu:
				# the time limit (update_crash_state(4)): on in replay mode
				_update_drive_view(1.0)
				_escape_to_replay()
				return
		_remember_pose()
		race.step(tick_input, tick_bits)
		game_frame += 1
		_after_step()
		if from_menu and race.state.race_over:
			# run_game: a finish or crash leaves for the evaluation screen
			_update_drive_view(1.0)
			_leave_race()
			return
	_update_drive_view(_accum / tick)


## Ticks to run now: the original's sound clock moves since the last read,
## else frame time's. Leaves in _accum the time since the last tick.
func _ticks_due(delta: float, tick: float) -> int:
	var sound := race.sound as Sound
	var count := sound.tick_clock() if sound != null else -1
	if count >= 0 and _clock_seen >= 0:
		var moved := posmod(count - _clock_seen, 0x10000)
		_clock_seen = count
		_accum = 0.0 if moved > 0 else minf(_accum + delta, tick)
		return moved
	_clock_seen = count
	_accum += delta
	var whole := floori(_accum / tick)
	_accum -= whole * tick
	return whole


## Drops the time and ticks counted so far, as after a pause.
func _restart_clock() -> void:
	_accum = 0.0
	_clock_seen = -1


## frame_callback's replay_unk2 moves elapsed_time2 a tick per tick time (two
## in fast play); update_gamestate catches up, then draws.
func _process_replay(delta: float) -> void:
	var tick := 1.0 / race.state.fps
	for i in _ticks_due(delta, tick):
		if replay_stopped:
			continue
		for n in (2 if replay_fast else 1):
			if replay_recorded > replay_target:
				replay_target += 1
			elif not replay_ended:
				set_replay_stopped(true)
				replay_ended = true
	if replay_stopped:
		_restart_clock()
	var moved := race.state.game_frame != replay_target
	_replay_catch_up(replay_target)
	if moved or not replay_stopped or replay_redraw:
		if replay_redraw and not moved:
			drive_camera.refresh_pose(true)  # update_frame places modes 1-3 each frame
			if follower != null:
				follower.drive_camera.refresh_pose(true)
		replay_redraw = false
		_update_drive_view(1.0 if replay_stopped else _accum / tick)


## Forward only.
func _replay_catch_up(frame: int) -> void:
	replay_target = frame
	while race.state.game_frame < frame:
		replay_step()


func replay_step() -> void:
	_remember_pose()
	race.step_replay()
	game_frame += 1
	_after_step()


## is_in_replay; audio_carstate silences the cars when stopped.
func set_replay_stopped(on: bool) -> void:
	replay_stopped = on
	if race.sound != null:
		race.sound.set_stopped(on)


## byte_449E6 0 (play) or 3 (fast play), is_in_replay 0.
func replay_play(fast: bool) -> void:
	replay_fast = fast
	_restart_clock()
	set_replay_stopped(false)


## run_game's replaybar_enabled; never in the idle demo.
func replay_bar_enabled() -> bool:
	return race != null and race.state.replaying and not demo and not rewinding \
		and (replaybar_toggle or replay_stopped)


## loc_22298: is_in_replay 1, run_game ends (no evaluation).
func _end_demo() -> void:
	if halted:
		return
	set_replay_stopped(true)
	_leave_race()


func replay_to_start() -> void:
	replay_restore(0)


## restore_gamestate(frame); the caller runs on to `frame`. Camera settings are
## globals, not part of the state.
func replay_restore(frame: int) -> void:
	var mode := race.camera.mode
	var dash := race.camera.dashboard_on
	var follow := race.state.follow_opponent
	var plugin_camera := drive_camera.plugin_camera
	var second := [follower.rig.mode, follower.rig.dashboard_on, follower._follow_other,
		follower.drive_camera.plugin_camera] if follower != null else []
	var from := race.state.game_frame
	race.restore_gamestate(frame, func() -> void: _reset_car(false, false))
	if follower != null:
		follower.rig.mode = second[0]
		follower.rig.dashboard_on = second[1]
		follower._follow_other = second[2]
		follower.drive_camera.set_mode(second[0])
		if second[3] >= 0:
			follower.drive_camera.set_plugin_camera(second[3])
	_sounds_tick = -1
	race.camera.mode = mode
	race.camera.dashboard_on = dash
	race.state.follow_opponent = follow
	drive_camera.set_mode(mode)
	if plugin_camera >= 0:
		drive_camera.set_plugin_camera(plugin_camera)
	_remember_pose()
	drive_camera.refresh_pose(true)
	if follower != null:
		follower.drive_camera.refresh_pose(true)
	replay_target = frame
	replay_ended = false
	replay_redraw = true
	if frame == 0 or race.state.game_frame != from:
		plugin_views.jumped(from, race.state.game_frame)


## True while a rewind holds this view's race; a seat view asks its leader.
func race_rewinding() -> bool:
	return leader.rewinding if leader != null else rewinding


## Copies for quick rewinds, only while a plugin that is on rewinds.
func prepare_rewinds() -> void:
	if race.human_opponent or not plugins.needs_feature("rewind"):
		race.rewind_copies = null
	elif race.rewind_copies == null:
		race.rewind_copies = RewindCopies.new()


## Holds the drive `ticks` before the tick the hold began at, as far back as
## the copies go; the tick shown, or -1 when no drive is on or two drive.
func rewind_by(ticks: int) -> int:
	if not rewinding:
		if not from_menu or halted or demo or leader != null or _recorder.replaying \
				or race.state.replaying or race.state.intro_active or race.state.input_mode == 0 \
				or (race.opponent != null and race.opponent.human):
			return -1
		_stop_as_replay()
		rewinding = true
		if race.rewind_copies != null:
			race.rewind_copies.begin_rewind()
		set_replay_stopped(true)
	var target := clampi(replay_recorded - ticks, 0, replay_recorded)
	if target != race.state.game_frame:
		replay_restore(target)
		_replay_catch_up(target)
	return race.state.game_frame


## Drives on from the tick a rewind shows, the recording after it dropped; the
## run keeps its high score. False when no rewind holds the drive.
func drive_on() -> bool:
	if not rewinding:
		return false
	rewinding = false
	if race.rewind_copies != null:
		race.rewind_copies.end_rewind()
	race.state.replaying = false
	_cut_recording()
	set_replay_stopped(false)
	_restart_clock()
	return true


## handle_ingame_kb_shortcuts in loop_game(3): as in a drive, plus r the replay
## bar; then one picture is drawn.
func replay_key(code: String) -> void:
	if code == "r":
		replaybar_toggle = not replaybar_toggle
	else:
		drive_camera.key(code)
	replay_redraw = true


## update_crash_state(4) (Esc, time limit, full buffer's Yes): run_game goes on
## in replay mode under the panel.
func _escape_to_replay() -> void:
	escaped = true
	enter_replay()
	if race.sound != null:
		race.sound.set_stopped(true)  # is_in_replay 1, audio_carstate
	left_race.emit()


## Stopped over the last picture; game_recordedframes is the ticks driven.
func enter_replay() -> void:
	_stop_as_replay()
	race.state.intro_active = false  # game_replay_mode 2 ends the intro's mode 1
	drive_camera.replay_started()
	if follower != null:
		follower.drive_camera.replay_started()
	replay_redraw = true


func _stop_as_replay() -> void:
	race.state.replaying = true
	replay_stopped = true
	replay_fast = false
	replay_recorded = race.rpl.size()
	replay_target = race.state.game_frame
	replay_ended = false


## loc_244A7: the recording ends at this tick.
func _cut_recording() -> void:
	race.rpl.resize(race.state.game_frame)
	if race.plugins != null:
		race.rpl_bits.resize(race.state.game_frame)


## View Replay (byte_43966 4): run_game again on the recording, mode 0, no
## dashboard, run to its end and stopped.
func view_replay() -> void:
	race.state.eval_replay = true
	race.state.continued = false  # byte_43966 4 clears bit 2
	race.state.replaying = true
	replay_recorded = race.rpl.size()
	race.camera.dashboard_on = false
	drive_camera.set_mode(0)
	if follower != null:
		follower.rig.dashboard_on = false
		follower.drive_camera.set_mode(0)
	escaped = true
	halted = false
	if race.sound != null:
		race.sound.begin_race(race)
		race.sound.set_stopped(true)
	replay_stopped = true
	replay_fast = false
	replay_restore(0)
	_replay_catch_up(replay_recorded)
	replay_ended = false
	set_process_unhandled_input(false)
	_update_drive_view(1.0)


## False under an opaque screen: no current camera, so no 3D pass, and the 2D
## layers hidden; true draws the race again as it was. Seat views follow.
func set_drawn(on: bool) -> void:
	if on:
		camera.make_current()
		for layer in _hidden_layers:
			layer.visible = true
		_hidden_layers.clear()
	else:
		camera.clear_current(false)
		for child in get_children():
			var layer := child as CanvasLayer
			if layer != null and layer.visible:
				layer.visible = false
				_hidden_layers.append(layer)
	if follower != null:
		follower.set_drawn(on)


## "rbf": No drives on with the buffer moving on, Yes ends the drive
## (update_crash_state(4)).
func answer_buffer_full(stop: bool) -> void:
	buffer_full = false
	if stop:
		race.leave()
		_escape_to_replay()
		return
	if race.sound != null:
		race.sound.set_stopped(false)
	_restart_clock()
	halted = false
	set_process_unhandled_input(true)


## The Replay Menu's Main Menu: the sound stops, the picture stays.
func leave_replay() -> void:
	_leave_race()


func _update_drive_view(alpha: float) -> void:
	if race.state.replaying:
		drive_camera.apply_view()  # the panel or the dashboard may have come or gone
	plugin_views.begin(alpha)
	if leader != null:
		game_frame = leader.game_frame
	var cars: Array[CarView] = [car_view]
	if opponent_view != null:
		cars.append(opponent_view)
	var follow := followed_index()
	var nodes: Array[MeshInstance3D] = []
	var found: Array[bool] = []
	var bodies: Array[Vector3] = []
	for i in cars.size():
		var car := race.cars[i]
		bodies.append(car_body_at(i, alpha))
		cars[i].place(bodies[i], _prev_basis[i].slerp(car.body_basis(), alpha), car)
		# frame.c mode 0: the car the camera sits in is not drawn
		var inside := rig.mode == 0 and i == follow
		if inside:
			cars[i].node.visible = false
		nodes.append(cars[i].node)
		found.append(not inside)
	var sim_pos := _prev_pos[follow].lerp(race.cars[follow].position, alpha)
	var pos := Vector3(sim_pos.x, sim_pos.y, -(sim_pos.z + CarSim.Z_OFFSET))
	drive_camera.place(alpha, pos, cars[follow].node.basis)
	scenery.update_signs(race.state.signs_hit)
	_debris.update(race, nodes, found, track_meshes, bodies)
	for i in cars.size():
		cars[i].update_wheels(race.cars[i], camera)
	hud.update()
	scenery.update_animated(game_frame)
	_truck.update(race)
	scenery.update_view_sectors(camera)
	free_camera.sync_from_camera()
	drive_camera.apply_offset()
	plugin_views.end()
	if follower != null:
		follower._update_drive_view(alpha)


## The menus take over; the picture stays.
func _leave_race() -> void:
	if race.sound != null:
		race.sound.end_race()  # audio_carstate, audio_remove_driver_timer
	halted = true
	left_race.emit()


## Continue Driving (loc_2444C) or Re-Start Driving (loc_24416), then loc_244B0:
## camera mode 0 with the dashboard, not following, no penalty shown.
func resume_drive(restart: bool) -> void:
	race.state.replaying = false  # game_replay_mode 0
	race.state.eval_replay = false  # byte_43966 1 (Re-Start) or 3
	if restart:
		race.state.continued = false
		# loc_24416: framespersec2, init_game_state(-1), game_recordedframes 0
		race.state.fps = CarSim.TICKS_PER_SECOND
		replay = null
		_rec_event("r")
		_reset_car()
	else:
		if replay_target != replay_recorded:
			race.state.continued = true  # loc_24453, after "con"
		# loc_244A7: elapsed_time2 = game_recordedframes = game_frame
		_cut_recording()
		race.state.end_kind = 0
		race.state.end_ticks = 0
		race.state.end_ticks_needed = 1
		race.state.race_over = false
		if race.sound != null:
			race.sound.begin_race(race)
	race.camera.mode = 0
	race.camera.dashboard_on = true
	race.state.follow_opponent = false
	race.player.guide.show_penalty = 0
	drive_camera.set_mode(0)
	if follower != null:
		follower.rig.mode = 0
		follower.rig.dashboard_on = true
		follower._follow_other = false
		follower.drive_camera.set_mode(0)
	_restart_clock()
	escaped = false
	halted = false
	set_process_unhandled_input(true)


func _process(delta: float) -> void:
	if leader != null:
		_seat_keys()  # the leader steps and draws this view
		return
	if plugin_views != null:
		plugin_views.watch()  # while halted too
	var running := not (_scripted or halted)
	if running and _drive and not _free:
		_process_drive(delta)
		return
	_clock_seen = -1  # the sound's clock runs on while the race waits
	if running:
		_process_free(delta)


## A stopped replay draws only after such a key.
func _seat_keys() -> void:
	if not _drive or router == null or not is_instance_valid(leader) or leader.race == null:
		return
	for action: String in seat_keys:
		if router.just_pressed(action):
			if leader._recorder.replaying:
				continue
			drive_camera.key(str(seat_keys[action]))
			leader.replay_redraw = true
			if leader.halted:
				_update_drive_view(1.0)


## The debug views: animations keep their game rate.
func _process_free(delta: float) -> void:
	var tick := 1.0 / (race.state.fps if race != null else CarSim.TICKS_PER_SECOND)
	_accum += delta
	while _accum >= tick:
		game_frame += 1
		_accum -= tick
	scenery.update_animated(game_frame)
	scenery.update_view_sectors(camera)
	car_view.update_wheels(sim, camera)
	free_camera.process(delta)


func _unhandled_input(event: InputEvent) -> void:
	if demo:
		# kb_get_char: a key that reaches the keyboard buffer, or a mouse button
		if event is InputEventKey and event.pressed and not event.echo and not event.keycode in MODIFIER_KEYS:
			_end_demo()
		elif event is InputEventMouseButton and router.pointer_pressed(event):
			_end_demo()
		return
	if _drive and not _free and event is InputEventMouse:
		# the mouse only ends the start sequence (mouse_butstate & 3)
		if event is InputEventMouseButton and router.pointer_pressed(event):
			_skip_intro_key(KEY_NONE)
		return
	if not _drive or _free:
		free_camera.input(event, _drive)
	if event is InputEventKey and event.pressed and not event.echo:
		_race_action(router.key_action(event), event.keycode)


## Esc goes to the replay panel: a race from the menus, driven now.
func takes_escape() -> bool:
	return from_menu and not halted and race != null and not race.state.replaying


## "" for a key without a race action, which may end the start sequence.
func _race_action(action: String, keycode: Key) -> void:
	match action:
		"debug_free_camera":
			if _drive and Debug.ENABLED:
				_free = not _free
				drive_camera.refresh_pose(true)
			else:
				_skip_intro_key(keycode)
		_ when CAMERA_KEYS.has(action):
			if _drive and not _free and not _recorder.replaying:
				var code: String = CAMERA_KEYS[action]
				_rec_event(code)
				drive_camera.key(code)
		"race_escape":
			# handle_ingame_kb_shortcuts: Esc is update_crash_state(4, 0), not in the intro
			if takes_escape():
				if not race.state.intro_active:
					race.leave()
				_escape_to_replay()
		"debug_reset":
			if _drive and Debug.ENABLED and not _recorder.replaying:
				_rec_event("r")
				_reset_car()
		_:
			_skip_intro_key(keycode)


## As the key or mouse button would: ends the demo, acts, or ends the start
## sequence.
func _device_action(action: String) -> void:
	if not is_processing_unhandled_input() or not router.has_action(action):
		return
	if demo:
		_end_demo()
		return
	var group := str(router.actions[action]["group"])
	if group == "pointer":
		if _drive and not _free and action in ["pointer_left", "pointer_right"]:
			_skip_intro_key(KEY_NONE)
		return
	if not group in InputRouter.RACE_GROUPS:
		# a mirror of a held race action ends the start sequence too
		var mirror := str(router.actions[action].get("mirrors", ""))
		if router.has_action(mirror) and str(router.actions[mirror]["group"]) == "race" and int(router.actions[mirror].get("code", 0)) == 0:
			_skip_intro_key(KEY_NONE)
		return
	_race_action(action if int(router.actions[action].get("code", 0)) != 0 else "", KEY_NONE)


## handle_ingame_kb_shortcuts: a key that is no shortcut (d, Esc, c, h, m, r, t,
## F1-F4) ends the start sequence.
func _skip_intro_key(keycode: Key) -> void:
	if not _drive or _free or _recorder.replaying or not race.state.intro_active:
		return
	if keycode in [KEY_ESCAPE, KEY_H, KEY_M, KEY_R] or keycode in MODIFIER_KEYS:
		return  # shortcuts, and keys that give the buffer no character
	_rec_event("s")
	race.skip_intro()
	_after_step()
