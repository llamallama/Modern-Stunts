class_name TrackView
extends Node3D
## The game scene: a track drawn in 3D and, in drive mode, the player's car stepped at the original's
## 20 ticks per second, drawn between ticks by interpolation and seen through the original's camera
## modes. The debug views (--free, --labels, --cams, --sequence, --gallery) use a free camera instead.
## Each part of the picture has its own helper in game/view/.
## Input comes through `router` (InputRouter; Game's, else one of its own): the held race actions as
## the input byte, each tick's through its race_input filter; the keys of the race's pressable actions
## (Esc, the camera keys, the debug keys) and devices' presses of them (device_pressed).
## Seat views (add_seat_view, for a plugin's race container: ViewRegistry.set_race_container; not in
## the original): a second TrackView (`leader` set, `seat` 1) draws the same race from the opponent's
## car: its own scene, Hud, dashboard and camera settings (rig: its own CameraRig reading the race's
## trackside and track cameras), no input but its camera actions (seat_keys), no sound, no plugin
## hooks but seat_frame (their sim nodes drawn); the leader steps the race and has it remember,
## follow the jumps and draw.

const TILE := TrackScenery.TILE
## The camera actions and the codes DriveCamera.key takes.
const CAMERA_KEYS := {"camera_cycle": "c", "camera_dashboard": "d", "camera_follow": "t", "camera_1": "1", "camera_2": "2", "camera_3": "3", "camera_4": "4"}

var data: StuntsData
var data_dir := ""
var track: Track
var meshes: ShapeMesh  # cars, crash pieces, colors
var track_meshes: TrackMesh  # every track shape: roads, scenery, signs (see track_mesh.gd)
var camera: Camera3D
## The race in drive mode; `sim` is its player's car (for pictures without a race, a car on its own).
var race: Race
var sim: CarSim
var dashboard: Dashboard
var game_frame := 0  # state.game_frame

## Set by Game before the race starts: the view entries (a default ViewRegistry without), which make
## each helper of the picture (today's classes unless a plugin replaced one), the plugins (null
## without) and the sound tables (null without). The plugins' own drawing goes through plugin_views.
var views: ViewRegistry
var plugins: PluginHost
var sounds: SoundRegistry
## The plugins' nodes, overlays and frame (PluginViews).
var plugin_views: PluginViews
## The track's shapes placed in the scene.
var scenery: TrackScenery
## The debug views' camera (and their key list).
var free_camera := FreeCamera.new()
## The drive view's camera in the original's modes.
var drive_camera := DriveCamera.new(self)
var car_view: CarView
## The opponent's car (with an opponent in the race).
var opponent_view: CarView
## The 2D picture over the 3D view: dashboard, timer, texts, windscreen cracks, water, explosion.
var hud: Hud
var _truck := StartTruck.new()
## The pieces of a crashed car or a hit sign.
var _debris: DebrisView
## The horizon and clouds (skybox_op).
var _sky: SkyView
var _world_env: WorldEnvironment
var _lighting: RaceLighting
## The tick whose sound events went to the plugins' listeners last (SoundRegistry.after_tick).
var _sounds_tick := -1

## Drive mode (otherwise a debug view), and the free camera switched on in it (F, debug).
var _drive := false
var _free := false
## Time not stepped yet, in seconds.
var _accum := 0.0
## Each car's pose after the tick before, for the pictures between ticks: its position, its shape's
## position (frame.c draws it at car_posWorld1 >> 6, the body) and its turn.
var _prev_pos: Array[Vector3] = [Vector3.ZERO, Vector3.ZERO]
var _prev_body: Array[Vector3] = [Vector3.ZERO, Vector3.ZERO]
var _prev_basis: Array[Basis] = [Basis.IDENTITY, Basis.IDENTITY]
## --place=tile_x,tile_row_north,heading_degrees (debug): where the car starts instead of the start line.
var _start_place := PackedFloat64Array()
## --drive-shots is running the sim itself (debug only).
var _scripted := false
## Recording and replay of a drive (debug only).
var _recorder := DriveRecorder.new()
var _sound_player := SoundPlayer.new()
var _flag_cache := {}
## Set by Game before the race starts from the menus: the flags it runs with (instead of the command
## line's), and Esc leaves the race (left_race).
var launch_flags := {}
var from_menu := false
## Set by Game: the program's sound, which the race plays through (begin_race at each start,
## end_race when it is left); otherwise (debug flags) the race makes its own.
var sound: SoundBackend
## The race has been left (from_menu): nothing runs, the last picture stays.
var halted := false
## It was left with Esc (the drive ended by update_crash_state(4), for the replay panel), not at its end.
var escaped := false
## Set by Game before the race starts: a replay file to play (its track, cars and inputs) instead of a drive.
var replay: ReplayFile
## Set by Game: the track itself instead of the file of --track (a replay's track).
var track_data: Track
## Load REPLAY from the Replay Menu: what the replay before leaves (replay_globals, _carry).
var replay_carry := {}
## run_game with idle_expired (the menus' idle demo): the replay plays at once in camera mode
## `demo_camera`, with no panel, no dashboard and the cars heard, until a key (kb_get_char), a held key
## or mouse button (get_kb_or_joy_flags) or the replay's end (byte_449DA); then the race is left.
var demo := false
var demo_camera := 0
## run_game's replay mode (game_replay_mode 2, state.replaying): is_in_replay (stopped), byte_449E6 3
## (fast play: two ticks each period), elapsed_time2 (the tick the replay has got to; the sim catches up
## with it), game_recordedframes, replaybar_toggle (key R), and byte_449DA once the replay has reached
## its end (the panel stops it and clears this).
var replay_stopped := true
var replay_fast := false
var replay_target := 0
var replay_recorded := 0
## The sim and track plugins this race runs with (PluginHost.sim_plugin_versions once its cars are
## filtered and its plugin side made): what a replay saved from it names (ReplayFile's sidecar).
var race_plugins := {}
## Their options' values that change the race (PluginHost.option_values_of; a replay's own while
## it plays, else the settings' at the start, the .TRX's for the track's pieces' plugins:
## _start_options; use_race_options keeps them for the race, Restart included): what a replay saved
## from it records.
var race_options := {}
## The track's plugin pieces (PieceMap.create), null for a track without: drawn by the scenery, its
## TrackMap's probes and the player's guide through them; the race then never enters a .HIG table.
var piece_map: PieceMap
var replaybar_toggle := true
var replay_ended := false
## The drive stopped to ask "rbf" (the replay buffer is full; byte_46467).
var buffer_full := false
## The picture is drawn again on the next frame (while stopped the original draws only after a
## shortcut key or a jump; loop_game(3) waits for input meanwhile).
var replay_redraw := false
## The race timer has been drawn, which sets the colour of this run_game's FONTLED (loaded by
## setup_player_cars) to dialog_fnt_colour; until then the replay panel's LED times have the file's.
var fontled_recoloured := false

## Where the input comes from (set by Game; one of its own otherwise).
var router: InputRouter
## Seat views (add_seat_view): the view that runs the race (null for that one), the seat view (null
## without), the car this view sits in (0 the player, 1 the opponent), and whether it shares the window
## with another picture (false alone in the window: the replay panel's rows are then left free of the
## 3D view; a race container sets it).
var leader: TrackView
var follower: TrackView
var seat := 0
var shares_window := false
## A second view's camera actions: plugin action -> DriveCamera.key code.
var seat_keys := {}
var _own_rig: CameraRig
var _follow_other := false

## The camera settings this view draws with (mode, dashboard, the chase camera's): the race's
## CameraRig, or a second view's own.
var rig: CameraRig:
	get:
		return _own_rig if _own_rig != null else (race.camera if race != null else null)

signal left_race


func _ready() -> void:
	var flags := _flags()
	# The original game folder is always given: --data-dir=PATH, or env STUNTS_DIR.
	var dir := str(flags.get("data-dir", OS.get_environment("STUNTS_DIR")))
	if dir.is_empty() or dir == "true" or not FileAccess.file_exists(dir.path_join("GAME1.P3S")):
		push_error("Give the original Stunts game folder: --data-dir=PATH (or env STUNTS_DIR).")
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
		# --window=WIDTHxHEIGHT: a normal window of that size instead of the maximized one
		var size: PackedStringArray = str(flags["window"]).split("x")
		if size.size() == 2:
			get_window().mode = Window.MODE_WINDOWED
			get_window().size = Vector2i(int(size[0]), int(size[1]))
	if Debug.ENABLED and flags.has("soundboard"):
		# --soundboard: the race's sounds outside the game (game/view/soundboard.gd), in place of this scene
		get_tree().root.add_child.call_deferred(Soundboard.new(dir, flags))
		queue_free()
		return
	data = StuntsData.load_dir(dir) if leader == null else leader.data
	if views == null:
		views = ViewRegistry.new()
	# a second view's plugin hook is seat_frame alone (PluginViews; it draws the sim's entities too)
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
		meshes = leader.meshes
		track_meshes = leader.track_meshes
	else:
		track = track_data if track_data != null else Track.load_file(flags.get("track", dir.path_join("DEFAULT.TRK")))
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
	env.environment = _lighting.environment(self)
	add_child(env)

	scenery.build()
	if flags.has("labels"):
		scenery.build_labels()

	camera = Camera3D.new()
	camera.fov = ShapeMesh.CAMERA_FOV
	camera.near = float(flags.get("near", 0.5)) if Debug.ENABLED else 0.5  # --near=N: debug, the cockpit's 0.02 shows depth problems
	camera.far = 1500.0
	add_child(camera)
	free_camera.camera = camera
	_sky = views.make("sky_view", [self]) as SkyView
	if not _lighting.own_sky():
		_sky.build(_world_env, flags)
	free_camera.build_help(self)
	free_camera.set_pose(Vector3(15 * TILE, 12, 3 * TILE), 0.0, -0.5)
	if flags.has("labels"):
		free_camera.set_pose(Vector3(14 * TILE, 200, -14 * TILE), 0.0, -PI / 2)
	if not (flags.has("labels") or flags.has("free") or flags.has("cams") or flags.has("sequence") or flags.has("gallery")):
		_setup_drive(dir, flags.get("car", "COUN"))
	_lighting.finish(self, _world_env)
	if Debug.ENABLED and flags.has("out"):
		free_camera.help.visible = false  # captures for review show only the picture
	if Debug.ENABLED and flags.has("gallery"):
		await Gallery.new().run(self, flags["gallery"])
		return
	if _drive and flags.has("drive-shots"):
		await _drive_shots(flags)
		get_tree().quit()
		return
	if flags.has("sequence"):
		await DebugCaptures.sequence(self, flags["sequence"])
		get_tree().quit()
	elif flags.has("cams"):
		await DebugCaptures.cams(self, flags["cams"], flags["out"])
		get_tree().quit()


## --drive-shots=100,200 --input=1 --out=DIR (debug): runs the sim with a fixed input and saves the
## drive view at each tick count as drive_NN.png. --crash-at=TICK [--crash-kind=2 for water] forces a crash.
func _drive_shots(flags: Dictionary) -> void:
	_scripted = true  # the frame loop must not step the sim with live keys meanwhile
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


## Command line flags (LaunchFlags), parsed once.
func _flags() -> Dictionary:
	if _flag_cache.is_empty():
		_flag_cache = launch_flags if not launch_flags.is_empty() else LaunchFlags.parse(_recorder)
	return _flag_cache


func _rec_event(code: String) -> void:
	if Debug.ENABLED and _flags().has("record"):
		_recorder.add_event(code)


func _rec_save() -> void:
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


## The race options of a race that is not a replay: the settings' values (PluginHost.
## option_values_of) of the sim plugins and of `piece_plugins` (its track's pieces'), each value the
## track's .TRX records (Track.options; TrackRegistry.problem refused one an option does not take) in
## place of the settings' one.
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


## Drive mode: the car, its track map (walls, planes, signs), the start truck, the dashboard and the
## overlays, then the car at the start line.
func _setup_drive(dir: String, car_id: String) -> void:
	if leader != null:
		_setup_second(dir, car_id)
		return
	var car_dir := StuntsData.car_dir(dir, car_id)
	var car := CarData.load_car(car_dir, car_id)
	var shape := StuntsData.load_car_shape(car_dir, car_id)
	if car == null or shape == null:
		push_error("Cannot load car %s" % car_id)
		return
	var pre := ResFile.load_file(dir.path_join("GAME.PRE"))
	var map: TrackMap = null
	if pre != null and pre.chunks.has("wall"):
		map = TrackMap.create(track, pre.chunks["wall"], pre.chunks["plan"])
		map.pieces = piece_map
	var flags := _flags()
	# the opponent menu's driver N (or --opponent=N, debug): driver N of the game folder's OPPn files races
	# too, in its car (--opp-car=ID) or by default the player's car, in the other paint
	var driver: OpponentData = null
	var opp_id := str(flags.get("opp-car", car_id))
	if opp_id == "":
		opp_id = car_id
	var opp_dir := StuntsData.car_dir(dir, opp_id)
	var opp_car: CarData = null
	var opp_shape: StuntsShape = null
	if (Debug.ENABLED or from_menu) and flags.has("opponent") and int(flags["opponent"]) > 0:
		driver = OpponentData.load_driver(dir, int(flags["opponent"]))
		opp_car = CarData.load_car(opp_dir, opp_id)
		opp_shape = StuntsData.load_car_shape(opp_dir, opp_id)  # its own copy: the wheels rewrite its vertices
		if driver == null or opp_car == null or opp_shape == null:
			push_error("Cannot load opponent %s in car %s" % [flags["opponent"], opp_id])
			driver = null
	var piece_plugins := piece_map.plugin_versions(plugins) if piece_map != null else {}
	if plugins != null:
		# the race's options (a replay's recorded ones, else the settings' now, the .TRX's for its
		# pieces' plugins) stand in for the settings while this race lasts, Restart included
		plugins.use_race_options({}, self)
		plugins.use_race_options(replay.options if replay != null else _start_options(piece_plugins), self)
		# the plugins' car_data filter: the race's car values, for every car or one
		car = plugins.sim.filter_car(car, car_id, "player")
		if opp_car != null:
			opp_car = plugins.sim.filter_car(opp_car, opp_id, "opponent")
	race = Race.new(map, car, driver, opp_car)
	race.human_opponent = flags.has("human-opponent")
	if plugins != null:
		race.set_plugins(plugins.sim.for_race())
		race_plugins = plugins.sim_plugin_versions()
		race_plugins.merge(piece_plugins)
		race_options = plugins.option_values_of(race_plugins)
	sim = race.player
	if map != null:
		# the word detect_penalty reads past a path's end, from the original's memory layout (AdLib driver)
		map.vm.set_penalty_route_word(LegacyLayout.penalty_route_word(dir, car_id, opp_id if driver != null else "", "ad"))
	if replay != null:
		# run_game with game_recordedframes: framespersec from the file, each tick's input from td16
		race.state.fps = replay.fps
		race.state.replaying = true
		race.rpl = replay.inputs
		if race.plugins != null and router != null:
			race.rpl_bits = replay.bits_for(router)  # the sidecar's plugin actions, by name
		replay_recorded = replay.frames
	# game_playermaterial and game_playertransmission (1 automatic), from the car menu
	var paint := int(flags.get("paint", "0"))
	sim.automatic = str(flags.get("transmission", "1")) != "0"
	if sound != null:
		race.sound = sound
	elif not from_menu and not _flags().has("out"):  # captures (--out) stay silent
		race.sound = Sound.new(dir, Sound.NATIVE, false, str(_flags().get("sound", "ad")))
		if race.sound.ok:
			_sound_player.build(self, race.sound)
	if map != null:
		scenery.build_signs(map.signs)
		_debris.build(self)
		_truck.build(self, data, race, meshes)
	car_view.setup(self, shape, meshes, paint)
	if race.opponent != null:
		opponent_view = views.make("car_view", [self, 1]) as CarView
		# game_opponentmaterial from the menus; otherwise (--opponent, debug) game_playermaterial xor 1
		var opp_paint := int(flags["opp-paint"]) if flags.has("opp-paint") else (paint ^ 1 if opp_shape.num_paints > 1 else 0)
		if opp_paint >= opp_shape.num_paints:
			opp_paint = 0
		opponent_view.setup(self, opp_shape, meshes, opp_paint)
		_debris.load_car_pieces(1, opp_dir, opp_id, meshes, opp_paint)
	# restunts.c sets cameramode 0 (first person) and the dashboard at every race start
	drive_camera.set_mode(0)
	if flags.has("place"):
		# --place=tile_x,tile_row_north,heading_degrees (0 = north, positive turns left): start there instead
		_start_place = flags["place"].split_floats(",")
	_debris.load_car_pieces(0, car_dir, car_id, meshes, paint)
	dashboard = views.make("dashboard", [car_dir, car_id, car]) as Dashboard
	hud.build()
	drive_camera.apply_view()
	if pre != null and pre.chunks.has("crak") and pre.chunks.has("cinf"):
		hud.crack = WindscreenCrack.parse(pre.chunks["crak"], pre.chunks["cinf"])
	_drive = true
	_reset_car(true)
	if replay != null:
		# run_game's replay branch: no dashboard, camera mode 0, restore_gamestate(0), then the replay run
		# through to its end (silently, is_in_replay 1), where it stands stopped
		race.camera.dashboard_on = false
		drive_camera.set_mode(0)
		replay_stopped = true
		if demo:
			# run_game's idle branch: the next camera mode, is_in_replay 0, from the first tick
			race.camera.mode = demo_camera
			drive_camera.set_mode(demo_camera)
			replay_stopped = false
		elif race.sound != null:
			race.sound.set_stopped(true)
		if demo:
			pass
		elif replay_carry.is_empty():
			_replay_catch_up(replay_recorded)
		else:
			_carry(replay_carry)
	plugin_views.scene_ready()
	_update_drive_view(1.0)
	free_camera.help.visible = false  # the game shows no text at the top of the screen


## A seat view (leader set; add_seat_view): the leader's race from car `seat` (the opponent's,
## in the opponent's car and paint), its own cars, debris, truck, dashboard and Hud.
func _setup_second(dir: String, car_id: String) -> void:
	race = leader.race
	sim = race.cars[seat]
	_own_rig = CameraRig.new()
	_own_rig.source = race.camera
	var flags := _flags()
	var opp_id := str(flags.get("opp-car", car_id))
	if opp_id == "":
		opp_id = car_id
	var car_dir := StuntsData.car_dir(dir, car_id)
	var opp_dir := StuntsData.car_dir(dir, opp_id)
	var shape := StuntsData.load_car_shape(car_dir, car_id)
	var opp_shape := StuntsData.load_car_shape(opp_dir, opp_id)
	if shape == null or opp_shape == null or race.opponent == null:
		push_error("Cannot load the cars of the second view")
		return
	var pre := ResFile.load_file(dir.path_join("GAME.PRE"))
	var paint := int(flags.get("paint", "0"))
	if race.map != null:
		scenery.build_signs(race.map.signs)
		_debris.build(self)
		_truck.build(self, data, race, meshes)
	car_view.setup(self, shape, meshes, paint)
	opponent_view = views.make("car_view", [self, 1]) as CarView
	var opp_paint := int(flags["opp-paint"]) if flags.has("opp-paint") else (paint ^ 1 if opp_shape.num_paints > 1 else 0)
	if opp_paint >= opp_shape.num_paints:
		opp_paint = 0
	opponent_view.setup(self, opp_shape, meshes, opp_paint)
	_debris.load_car_pieces(0, car_dir, car_id, meshes, paint)
	_debris.load_car_pieces(1, opp_dir, opp_id, meshes, opp_paint)
	var seat_dir := opp_dir if seat == 1 else car_dir
	var seat_id := opp_id if seat == 1 else car_id
	dashboard = views.make("dashboard", [seat_dir, seat_id, sim.car]) as Dashboard
	hud.build()
	if pre != null and pre.chunks.has("crak") and pre.chunks.has("cinf"):
		hud.crack = WindscreenCrack.parse(pre.chunks["crak"], pre.chunks["cinf"])
	_drive = true
	_second_reset()
	if replay != null:
		rig.dashboard_on = false
		drive_camera.set_mode(demo_camera if demo else 0)
	plugin_views.scene_ready()
	_update_drive_view(1.0)
	free_camera.help.visible = false


## A second view at the leader's (re)start: the cars' poses taken, camera mode 0 with the dashboard
## (restunts.c at a race start), not following the other car.
func _second_reset() -> void:
	_remember_pose()
	_accum = 0.0
	game_frame = 0
	rig.start_game()
	_follow_other = false
	drive_camera.set_mode(rig.mode)


## The Replay Menu's Load REPLAY (loc_2450A) keeps run_game going: the globals of the replay before
## (camera mode and the chase and trackside cameras' settings, the replay bar, following the opponent,
## the LED colour) stay, the dashboard goes (dashb_toggle 0), and init_game_state(-1) (init_unknown:
## elapsed_time2 0) leaves the replay stopped at its first tick (Game.load_replay gives them as
## `replay_carry`).
func _carry(c: Dictionary) -> void:
	race.camera.mode = c["mode"]
	race.camera.distance = c["distance"]
	race.camera.azimuth = c["azimuth"]
	race.camera.elevation = c["elevation"]
	race.camera.path_height = c["path_height"]
	drive_camera.set_mode(race.camera.mode)
	var cam := drive_camera.plugin_camera_index(str(c.get("plugin_camera", "")))
	if cam >= 0:
		drive_camera.set_plugin_camera(cam)  # a plugin camera stays as the mode does
	replaybar_toggle = c["replaybar"]
	fontled_recoloured = c["fontled"]
	# followOpponentFlag stays; without an opponent there is none to follow
	race.state.follow_opponent = c["follow"] and race.opponent != null


## What Load REPLAY keeps of this replay for the next (_carry).
func replay_globals() -> Dictionary:
	return {"mode": race.camera.mode, "distance": race.camera.distance, "azimuth": race.camera.azimuth,
		"elevation": race.camera.elevation, "path_height": race.camera.path_height,
		"replaybar": replaybar_toggle, "fontled": fontled_recoloured,
		"follow": race.state.follow_opponent, "plugin_camera": drive_camera.plugin_camera_id()}


## Puts the car where the original does: 210 units behind the start/finish tile's
## centre along its heading, and 36 units to the left of the car's line. Without `intro` it
## waits at the start line (the pause menu's Restart: init_game_state, no truck). `sound` starts the
## race's sound again.
func _reset_car(intro := false, sound := true) -> void:
	var col := 15
	var row := 15
	var angle := 512
	for r in Track.SIZE:
		for c in Track.SIZE:
			var id := scenery.item_at(c, r)
			if TrackMap.START_ELEMENTS.has(id):
				col = c
				row = r
				angle = TrackMap.START_ELEMENTS[id]
	var heading := angle * TAU / 1024.0
	var fwd := Vector3(sin(heading), 0.0, cos(heading))
	var left := Vector3(cos(heading), 0.0, -sin(heading))
	var center := Vector3((col + 0.5) * 1024.0, 0.0, (row + 0.5) * 1024.0 - CarSim.Z_OFFSET)
	if _start_place.size() == 3:
		# --place starts racing there at once (no truck, no waiting)
		race.place(Vector3(_start_place[0] * 1024.0, 0.0, _start_place[1] * 1024.0 - CarSim.Z_OFFSET), -deg_to_rad(_start_place[2]))
	elif intro and race.map != null and replay == null and not (Debug.ENABLED and _flags().has("no-intro")):
		race.begin_intro(center - fwd * 210.0 + left * 36.0, heading)
	else:
		race.start_waiting(center - fwd * 210.0 + left * 36.0, heading)
	_sounds_tick = -1
	if follower != null:
		follower._second_reset()
	if replay == null and not race.state.replaying:
		race.clear_recording()  # init_game_state(-1)
	_remember_pose()
	_accum = 0.0
	game_frame = 0
	race.camera.start_game()
	if Debug.ENABLED:
		# --camera=N starts in camera mode N (0-3), --dash=0 without the dashboard
		race.camera.mode = clampi(int(_flags().get("camera", "0")), 0, 3)
		race.camera.dashboard_on = _flags().get("dash", "1") != "0"
	drive_camera.set_mode(race.camera.mode)
	if race.sound != null and sound:
		race.sound.begin_race(race)


## car_posWorld1 >> 6: a car's body position in whole world units (original axes).
static func _car_body(car: CarSim) -> Vector3:
	return (car.wheels.body / 64.0).floor()


## The car the cameras follow: the opponent with followOpponentFlag (key T), else the player; a second
## view's: the other car while it follows that, else its own.
func followed() -> CarSim:
	if race == null or not following_other():
		return sim
	return race.cars[1 - seat]


## The index in race.cars of the car the cameras follow.
func followed_index() -> int:
	return 1 - seat if race != null and following_other() else seat


## The cameras follow the other car (followOpponentFlag for the leader, a second view's own).
func following_other() -> bool:
	if race == null or race.opponent == null:
		return false
	return _follow_other if leader != null else race.state.follow_opponent


func set_following_other(on: bool) -> void:
	if leader != null:
		_follow_other = on
	elif race != null:
		race.state.follow_opponent = on


## The 3D view leaves the replay panel's rows free (replay_bar_enabled), alone in the window: sharing
## it (shares_window) the panel lies over the pictures.
func panel_rows() -> bool:
	return not shares_window and replay_bar_enabled()


## A seat view of this race (the race's own view, in the tree with its race made): a TrackView from car `seat_no`
## (1, the opponent's, in its car and paint) added under `parent` (a SubViewport of its own world in a
## race container), its camera actions `keys` (plugin action -> DriveCamera.key code); it draws as
## this view steps the race. Null without an opponent in the race.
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


## Car `i`'s body position (car_posWorld1 >> 6, original units and axes) `alpha` of the way from the
## last tick to the current one, as it is drawn.
func car_body_at(i: int, alpha: float) -> Vector3:
	return _prev_body[i].lerp(_car_body(race.cars[i]), alpha)


## Remembers the cars' poses before a tick (or after a jump), so that pictures between ticks interpolate
## from them (a second view's too).
func _remember_pose() -> void:
	for i in race.cars.size():
		var car := race.cars[i]
		_prev_pos[i] = car.position
		_prev_body[i] = _car_body(car)
		_prev_basis[i] = car.body_basis()
	if follower != null:
		follower._remember_pose()


## Called after every sim tick: the end of the start sequence moves the car.
func _after_step() -> void:
	if sounds != null and race.state.game_frame != _sounds_tick:
		# the tick's sound events to the plugins' listeners, silent as the cars while is_in_replay
		_sounds_tick = race.state.game_frame
		sounds.after_tick(race, race.state.replaying and replay_stopped)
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


## The car's controls held now, as CarSim input bits (InputRouter.race_input: the arrows, Space
## 0x10 and Enter 0x20 by default, as get_kb_or_joy_flags; they also skip the start sequence).
func _keyboard_input() -> int:
	return router.race_input()


## Steps the sim for the time gone by (the keys, or the replay's input and keys) and draws the drive view.
func _process_drive(delta: float) -> void:
	if demo:
		# loc_2217D: a held key or mouse button, or the replay at its end, ends the demo
		if _keyboard_input() != 0 or router.pointer_buttons() != 0 or replay_ended:
			_end_demo()
			return
	if race.state.replaying:
		_process_replay(delta)
		return
	var input := _keyboard_input()
	var tick := 1.0 / race.state.fps
	_accum += delta
	if _recorder.replaying and _recorder.tick >= _recorder.replay_inputs.size():
		_recorder.replay_end_frames += 1
		if _recorder.replay_end_frames > 20:  # a moment of the last picture, then the recording is over
			get_tree().quit()
		_accum = 0.0
	while _accum >= tick:
		var tick_input := input
		if _recorder.replaying:
			if _recorder.tick >= _recorder.replay_inputs.size():
				_accum = 0.0
				break
			tick_input = _recorder.replay_inputs[_recorder.tick]
			for code in _recorder.replay_events.get(_recorder.tick, ""):
				if _free:
					continue
				if code == "r":
					_reset_car()
				elif code == "s":
					race.skip_intro()
					_after_step()
				else:
					drive_camera.key(code)
		else:
			# the plugins' race_input filter (none: the keys as they are)
			tick_input = router.tick_input(input, race.state.game_frame)
			if Debug.ENABLED and _flags().has("record"):
				_recorder.add_input(tick_input)
				if _recorder.tick % 20 == 19:
					_rec_save()
		_recorder.tick += 1
		if not race.state.intro_active and (race.state.input_mode != 0 or race.starts_race(tick_input, router.tick_plugin_bits)):
			# replay_unk2: the tick's input into the replay buffer
			var r := race.record(tick_input, router.tick_plugin_bits)
			if r == 1:
				_accum = 0.0
				if from_menu:
					# byte_46467: run_game asks "rbf" before the next tick (the menus show it)
					buffer_full = true
					halted = true
					if race.sound != null:
						race.sound.set_stopped(true)
					_update_drive_view(1.0)
					left_race.emit()
					return
				break
			if r == 2 and from_menu:
				# the time limit (update_crash_state(4)): run_game goes on in replay mode
				_update_drive_view(1.0)
				_escape_to_replay()
				return
		_remember_pose()
		race.step(tick_input, router.tick_plugin_bits)
		game_frame += 1
		_accum -= tick
		_after_step()
		if from_menu and race.state.race_over:
			# run_game: the race's end (a finish or crash; not the time limit, which opens the replay
			# panel) leaves for the opponent's time and the evaluation screen
			_update_drive_view(1.0)
			_leave_race()
			return
	_update_drive_view(_accum / tick)


## run_game in replay mode: frame_callback calls replay_unk2 every word_4499C ticks of the 100 Hz timer
## (one game tick's time), twice in fast play; it moves elapsed_time2 on up to game_recordedframes and
## at the end stops the replay (is_in_replay 1, byte_449DA 1). The main loop runs update_gamestate
## until game_frame has caught up, then draws.
func _process_replay(delta: float) -> void:
	var tick := 1.0 / race.state.fps
	_accum += delta
	while _accum >= tick:
		_accum -= tick
		if replay_stopped:
			continue
		for n in (2 if replay_fast else 1):
			if replay_recorded > replay_target:
				replay_target += 1
			elif not replay_ended:
				set_replay_stopped(true)
				replay_ended = true
	if replay_stopped:
		_accum = 0.0
	var moved := race.state.game_frame != replay_target
	_replay_catch_up(replay_target)
	if moved or not replay_stopped or replay_redraw:
		if replay_redraw and not moved:
			drive_camera.refresh_pose(true)  # update_frame puts the camera of modes 1-3 each frame (zoom, turn)
			if follower != null:
				follower.drive_camera.refresh_pose(true)
		replay_redraw = false
		_update_drive_view(1.0 if replay_stopped else _accum / tick)


## update_gamestate until game_frame is `frame` (forward only).
func _replay_catch_up(frame: int) -> void:
	replay_target = frame
	while race.state.game_frame < frame:
		replay_step()


## One update_gamestate of the replay.
func replay_step() -> void:
	_remember_pose()
	race.step_replay()
	game_frame += 1
	_after_step()


## is_in_replay: the replay stopped (1) or playing (0); audio_carstate silences the cars when stopped.
func set_replay_stopped(on: bool) -> void:
	replay_stopped = on
	if race.sound != null:
		race.sound.set_stopped(on)


## The panel's play buttons: byte_449E6 0 (play) or 3 (fast play), is_in_replay 0.
func replay_play(fast: bool) -> void:
	replay_fast = fast
	_accum = 0.0
	set_replay_stopped(false)


## Whether the 3D view leaves the bottom rows to the replay panel (run_game's replaybar_enabled:
## game_replay_mode 2 with replaybar_toggle or is_in_replay, never in the idle demo).
func replay_bar_enabled() -> bool:
	return race != null and race.state.replaying and not demo and (replaybar_toggle or replay_stopped)


## loc_22298 for the idle demo: is_in_replay 1, the sound stops, run_game ends (no evaluation).
func _end_demo() -> void:
	if halted:
		return
	set_replay_stopped(true)
	_leave_race()


## restore_gamestate(0) with elapsed_time1 0: init_game_state(0), the race back at its first tick; the
## camera mode and the dashboard are not part of the state.
func replay_to_start() -> void:
	replay_restore(0)


## restore_gamestate(frame) (Race.restore_gamestate: a copy of the state, or init_game_state(0) for
## tick 0); the caller runs the replay on to `frame`. The camera mode and the dashboard are globals,
## not part of the state.
func replay_restore(frame: int) -> void:
	var mode := race.camera.mode
	var dash := race.camera.dashboard_on
	var follow := race.state.follow_opponent
	var plugin_camera := drive_camera.plugin_camera
	var second := [follower.rig.mode, follower.rig.dashboard_on, follower._follow_other] if follower != null else []
	var from := race.state.game_frame
	race.restore_gamestate(frame, func() -> void: _reset_car(false, false))
	if follower != null:
		follower.rig.mode = second[0]
		follower.rig.dashboard_on = second[1]
		follower._follow_other = second[2]
		follower.drive_camera.set_mode(second[0])
	_sounds_tick = -1  # the ticks after it are heard again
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


## The replay panel's shortcut keys (handle_ingame_kb_shortcuts in loop_game(3)): c, F1-F4, d, t as
## in a drive, r the replay bar (replaybar_toggle); run_game then draws the picture once.
func replay_key(code: String) -> void:
	if code == "r":
		replaybar_toggle = not replaybar_toggle
	else:
		drive_camera.key(code)
	replay_redraw = true


## The drive's end by update_crash_state(4) (Esc, the time limit, the full buffer's Yes): byte_449DA;
## run_game goes on in replay mode under the replay panel.
func _escape_to_replay() -> void:
	escaped = true
	enter_replay()
	if race.sound != null:
		race.sound.set_stopped(true)  # is_in_replay 1, audio_carstate; playing it turns the sound back on
	left_race.emit()


## run_game in replay mode after a drive, stopped, over the picture drawn last (game_recordedframes:
## the ticks driven).
func enter_replay() -> void:
	race.state.replaying = true
	replay_stopped = true
	replay_fast = false
	replay_recorded = race.rpl.size()
	replay_target = race.state.game_frame
	replay_ended = false


## stuntsmain after end_hiscore's View Replay (byte_43966 4): run_game again with the race's recording,
## in replay mode (camera mode 0, no dashboard), restore_gamestate(0) and the replay run to its end,
## where it stands stopped under the replay panel.
func view_replay() -> void:
	race.state.eval_replay = true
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


## The menus' answer to "rbf" (the replay buffer is full): No drives on (the buffer moves on from now
## on), Yes ends the drive (update_crash_state(4)) for the replay panel.
func answer_buffer_full(stop: bool) -> void:
	buffer_full = false
	if stop:
		race.leave()
		_escape_to_replay()
		return
	if race.sound != null:
		race.sound.set_stopped(false)
	_accum = 0.0
	halted = false
	set_process_unhandled_input(true)


## Run_game's end in replay mode (the Replay Menu's Main Menu): the sound stops, the picture stays.
func leave_replay() -> void:
	_leave_race()


## Draws the cars interpolated between the last two ticks and puts the camera of the current mode.
func _update_drive_view(alpha: float) -> void:
	if race.state.replaying:
		drive_camera.apply_view()  # run_game sets the projection when the panel or the dashboard came or went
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
		# frame.c, camera mode 0: the car the camera sits in is not drawn (nor its tile looked up)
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
	plugin_views.end()
	if follower != null:
		follower._update_drive_view(alpha)


## The race over or left: the menus take over (their evaluation screen), the picture stays.
func _leave_race() -> void:
	if race.sound != null:
		race.sound.end_race()  # run_game's end: is_in_replay, audio_carstate, audio_remove_driver_timer
	halted = true
	left_race.emit()


## The replay menu's Continue Driving and Re-Start Driving (loc_2444C, loc_24416, then loc_244B0): the
## race goes on from where it stopped (the end of the drive cleared: game_3F6autoLoadEvalFlag,
## game_frame_in_sec), or from the start line (init_game_state); either way camera mode 0 with the
## dashboard, not following the opponent, no penalty shown.
func resume_drive(restart: bool) -> void:
	race.state.replaying = false  # game_replay_mode 0
	race.state.eval_replay = false  # byte_43966 1 (Re-Start) or 3 (Continue after the evaluation's replay)
	if restart:
		# loc_24416: framespersec back to framespersec2, init_game_state(-1), game_recordedframes 0
		race.state.fps = CarSim.TICKS_PER_SECOND
		replay = null
		_rec_event("r")
		_reset_car()
	else:
		# loc_244A7: elapsed_time2 = game_recordedframes = game_frame (the replay after it is dropped)
		race.rpl.resize(race.state.game_frame)
		if race.plugins != null:
			race.rpl_bits.resize(race.state.game_frame)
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
	_accum = 0.0
	escaped = false
	halted = false
	set_process_unhandled_input(true)


func _process(delta: float) -> void:
	if leader != null:
		_seat_keys()  # the leader steps and draws
		return
	if plugin_views != null:
		plugin_views.watch()  # race_pause, while halted too
	if _scripted or halted:
		return
	if _drive and not _free:
		_process_drive(delta)
	else:
		_process_free(delta)


## A second view's camera actions (seat_keys) pressed this frame: as the leader's camera keys, then
## the picture drawn again (a stopped replay draws only then).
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


## The debug views: the animations keep their game rate, the free camera flies.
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
		# kb_get_char: any key that reaches the keyboard buffer (not Shift, Ctrl or Alt alone), or a
		# mouse button, ends the demo
		if event is InputEventKey and event.pressed and not event.echo and not event.keycode in [KEY_SHIFT, KEY_CTRL, KEY_ALT, KEY_META, KEY_CAPSLOCK, KEY_NUMLOCK, KEY_SCROLLLOCK]:
			_end_demo()
		elif event is InputEventMouseButton and router.pointer_pressed(event):
			_end_demo()
		return
	if _drive and not _free and event is InputEventMouse:
		# the mouse only flies the free camera, never the car's view; run_game's left or right
		# button (mouse_butstate & 3) ends the start sequence
		if event is InputEventMouseButton and router.pointer_pressed(event):
			_skip_intro_key(KEY_NONE)
		return
	free_camera.input(event, _drive)
	if event is InputEventKey and event.pressed and not event.echo:
		_race_action(router.key_action(event), event.keycode)


## A pressable action of the race (InputRouter.RACE_GROUPS) by its key `keycode`, or "" for another
## key (which may end the start sequence).
func _race_action(action: String, keycode: Key) -> void:
	match action:
		"debug_free_camera":
			if _drive and Debug.ENABLED:
				_free = not _free
				drive_camera.refresh_pose(true)
			else:
				_skip_intro_key(keycode)
		"camera_cycle", "camera_dashboard", "camera_follow", "camera_1", "camera_2", "camera_3", "camera_4":
			if _drive and not _free and not _recorder.replaying:
				var code: String = CAMERA_KEYS[action]
				_rec_event(code)
				drive_camera.key(code)
		"race_escape":
			# handle_ingame_kb_shortcuts: Esc ends the drive (update_crash_state(4, 0)); run_game then
			# goes on in replay mode under the replay panel (the menus' ReplayPanel)
			if from_menu and not halted and race != null and not race.state.replaying:
				race.leave()
				_escape_to_replay()
		"debug_reset":
			if _drive and Debug.ENABLED and not _recorder.replaying:
				_rec_event("r")
				_reset_car()
		_:
			_skip_intro_key(keycode)


## A device pressed `action` (InputRouter.device_pressed) while the race takes input: in the demo it
## ends it, as a key does; a pressable race action acts as its key; a held race action ends the start
## sequence, as any other key; pointer_left / pointer_right end it as the mouse's buttons do.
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
		# a second player's copy of a held race action ("mirrors") ends the start sequence as the
		# player's does
		var mirror := str(router.actions[action].get("mirrors", ""))
		if router.has_action(mirror) and str(router.actions[mirror]["group"]) == "race" and int(router.actions[mirror].get("code", 0)) == 0:
			_skip_intro_key(KEY_NONE)
		return
	_race_action(action if int(router.actions[action].get("code", 0)) != 0 else "", KEY_NONE)


## handle_ingame_kb_shortcuts: during the start sequence every key that is not a shortcut
## (d, Esc, c, h, m, r, t, F1-F4) ends it; the held steering or accelerator then starts the race.
func _skip_intro_key(keycode: Key) -> void:
	if not _drive or _free or _recorder.replaying or not race.state.intro_active:
		return
	if keycode in [KEY_ESCAPE, KEY_H, KEY_M, KEY_R, KEY_SHIFT, KEY_CTRL, KEY_ALT, KEY_META, KEY_CAPSLOCK, KEY_NUMLOCK, KEY_SCROLLLOCK]:
		return  # other shortcuts, and keys that give the keyboard buffer no character
	_rec_event("s")
	race.skip_intro()
	_after_step()
