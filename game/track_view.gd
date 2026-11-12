extends Node3D
## 3D view of a track with a free-fly camera (WASD, Q/E, hold right mouse to look).

const TILE := 10.24
## Height of elevated terrain (terrain byte 6), in original units.
const HILL_HEIGHT := 450.0
## Item bytes 0xFD-0xFF only reserve the tiles of a multi-tile element.
const FILLER_MIN := 0xFD
## First of the hill-road elements: 4 rotations per paint job, in terrain slope order.
const HILL_ROAD_BASE := 182

var data: StuntsData
var data_dir := ""
var track: Track
var meshes: ShapeMesh  # cars, crash pieces, colors
var track_meshes: TrackMesh  # every track shape: roads, scenery, signs (see track_mesh.gd)
var camera: Camera3D
var _yaw := 0.0
var _pitch := -0.6
var _roll := 0.0
var _help: Label
var _speed := MOVE_SPEED

# Drive mode: a fixed-step CarSim drawn with interpolation, seen through the original's camera modes (CameraRig).
var _drive := false
var _free := false
var _sim: CarSim
var _car_node: MeshInstance3D
var _car_shape: StuntsShape
var _wheel_shape: CarWheelShape
var _car_shadow: CarShadow
var _car_ground_offset := 0  # CarGround.offset of the neutral model
## The camera of modes 1-3 (CameraRig.pose) after the last tick and the one before, so that it can be
## interpolated like the car (the original draws once per tick).
var _cam_prev := {}
var _cam_cur := {}
var _cam_index := -1  # the track camera (CameraRig.path_index) the current pose belongs to
## The horizon (skybox_op): a full-screen quad drawn first, the scenery file's skyline strips, the 8 clouds.
var _horizon: Horizon
var _world_env: WorldEnvironment
var _sky_material: ShaderMaterial
var _cloud_nodes: Array[MeshInstance3D] = []
## run_game_random: restunts.c sets get_kevinrandom() << 3 when a race starts; it turns the clouds around the horizon.
var _cloud_random := 0
var _accum := 0.0
var _prev_pos := Vector3.ZERO
## The car shape's position after the tick before: frame.c draws it at car_posWorld1 >> 6 (the body).
var _prev_body := Vector3.ZERO
var _prev_yaw := 0.0
var _prev_basis := Basis.IDENTITY
var _sign_nodes: Array[MeshInstance3D] = []
## One node per debris slot (Debris.SLOTS).
var _debris_nodes: Array[MeshInstance3D] = []
## The crash explosion (frame.c, shape_op_explosion).
var _explosion_sprite: TextureRect
## The windscreen cracks seen from inside (init_crak): the crack data, its picture and the line count that picture shows.
var _crack: WindscreenCrack
var _dashboard: Dashboard
var _dash_sprite: TextureRect
var _crack_sprite: TextureRect
var _timer_sprite: TextureRect
var _timer_font: GameFont
var _seatbelt_sprite: TextureRect
var _seatbelt_font: GameFont
var _seatbelt_text := ""
var _crack_shown := -1
## The water rising over the cockpit view when the car sinks (do_sinking).
var _sink_rect: ColorRect
## The car file's exp0-exp3 meshes: the player's crash pieces (sceneshapes3 4-7).
var _car_debris_meshes: Array[ArrayMesh] = []
## byte_3C0C6: the paint of animated elements for each game frame (mod 16).
const ANIMATED_PAINT := [0, 0, 0, 0, 1, 1, 1, 1, 2, 2, 2, 2, 3, 3, 3, 3]
## Elements with paint -1 (windmill, highway entrance lights, Joe's neon): [node, shape name].
var _animated: Array = []
var _game_frame := 0  # state.game_frame
var _shown_paint := 0
## Placed shapes with lines: {node, name, rotation, unk, groups: [[mask, node]]}.
var _line_objects: Array[Dictionary] = []
var _status: Label
var _start_place := PackedFloat64Array()

const MOVE_SPEED := 5.0
const FAST_FACTOR := 5.0  # holding Ctrl multiplies the free camera speed
const LOOK_KEY_SPEED := 0.8
const WHEEL_STEP := 8.0


func _ready() -> void:
	var flags := _flags()
	# The original game folder is always given: --data-dir=PATH, or env STUNTS_DIR.
	var dir := str(flags.get("data-dir", OS.get_environment("STUNTS_DIR")))
	if dir.is_empty() or dir == "true" or not FileAccess.file_exists(dir.path_join("GAME1.P3S")):
		push_error("Give the original Stunts game folder: --data-dir=PATH (or env STUNTS_DIR).")
		get_tree().quit(1)
		return
	data_dir = dir
	if Debug.ENABLED and flags.has("window"):
		# --window=WIDTHxHEIGHT: a normal window of that size instead of the maximized one
		var size: PackedStringArray = str(flags["window"]).split("x")
		if size.size() == 2:
			get_window().mode = Window.MODE_WINDOWED
			get_window().size = Vector2i(int(size[0]), int(size[1]))
	data = StuntsData.load_dir(dir)
	track = Track.load_file(flags.get("track", dir.path_join("DEFAULT.TRK")))
	meshes = ShapeMesh.new(data)
	track_meshes = TrackMesh.new(data)

	var env := WorldEnvironment.new()
	_world_env = env
	env.environment = Environment.new()
	env.environment.background_mode = Environment.BG_COLOR
	env.environment.background_color = meshes.material_color(17)
	add_child(env)

	_build_terrain()
	_build_fences()
	_build_items()
	if flags.has("labels"):
		_build_labels()

	camera = Camera3D.new()
	camera.fov = ShapeMesh.CAMERA_FOV
	camera.near = float(flags.get("near", 0.5)) if Debug.ENABLED else 0.5  # --near=N: debug, the cockpit's 0.02 shows depth problems
	camera.far = 1500.0
	add_child(camera)
	_build_sky(flags)
	_build_help()
	_set_camera(Vector3(15 * TILE, 12, 3 * TILE), 0.0, -0.5)
	if flags.has("labels"):
		_set_camera(Vector3(14 * TILE, 200, -14 * TILE), 0.0, -PI / 2)
	if not (flags.has("labels") or flags.has("free") or flags.has("cams") or flags.has("sequence") or flags.has("gallery")):
		_setup_drive(dir, flags.get("car", "COUN"))
	if Debug.ENABLED and flags.has("out"):
		_help.visible = false  # captures for review show only the picture
		if _status != null:
			_status.visible = false
	if Debug.ENABLED and flags.has("gallery"):
		await Gallery.new().run(self, flags["gallery"])
		return
	if _drive and flags.has("drive-shots"):
		# --drive-shots=100,200 --input=1 --out=DIR: run the sim with a fixed input, save a chase view at each tick count
		_scripted = true  # the frame loop must not step the sim with live keys meanwhile
		DirAccess.make_dir_recursive_absolute(flags["out"])
		var done := 0
		var input := int(flags.get("input", "1"))
		var shots: PackedStringArray = flags["drive-shots"].split(",")
		for i in shots.size():
			while done < int(shots[i]):
				_prev_pos = _sim.position
				_prev_body = _car_body()
				_prev_yaw = _sim.yaw
				_prev_basis = _sim.body_basis()
				_sim.step(input)
				_after_step()
				if Debug.ENABLED and flags.has("crash-at") and done == int(flags["crash-at"]):
					_sim.crash(int(flags.get("crash-kind", "1")), "debug")  # --crash-at=TICK [--crash-kind=2 for water]: force a crash
				_game_frame += 1
				done += 1
			_accum = 0.0
			_update_drive_view(1.0)
			await get_tree().process_frame
			await get_tree().process_frame
			get_viewport().get_texture().get_image().save_png("%s/drive_%02d.png" % [flags["out"], i])
		get_tree().quit()
		return

	if flags.has("sequence"):
		await _capture_sequence(flags["sequence"])
		get_tree().quit()
	elif flags.has("cams"):
		# --cams="tile_x,height,tile_row,yaw,pitch[,roll];..." --out=DIR saves cam_NN.png per camera
		DirAccess.make_dir_recursive_absolute(flags["out"])
		var list: PackedStringArray = flags["cams"].split(";")
		for i in list.size():
			var v := list[i].split_floats(",")
			_set_camera(Vector3(v[0] * TILE, v[1], -v[2] * TILE), v[3], v[4])
			if v.size() > 5:
				camera.rotation.z = v[5]  # optional roll
			await get_tree().process_frame
			await get_tree().process_frame
			get_viewport().get_texture().get_image().save_png("%s/cam_%02d.png" % [flags["out"], i])
		get_tree().quit()


## Command line flags after `--`: `--name=value` or `--name`.
func _flags() -> Dictionary:
	if not _flag_cache.is_empty():
		return _flag_cache
	var flags := {}
	for arg in OS.get_cmdline_user_args():
		if not arg.begins_with("--"):
			continue
		var parts := arg.substr(2).split("=", true, 1)
		if Debug.ENABLED or not parts[0] in Debug.DEBUG_FLAGS:
			flags[parts[0]] = parts[1] if parts.size() > 1 else true
	if Debug.ENABLED and flags.has("replay"):
		# the recording remembers the flags of the session (car, track, chase ...); those not given now are taken from it
		_load_replay(flags["replay"])
		for name in _replay_flags:
			if not flags.has(name):
				flags[name] = _replay_flags[name]
	_flag_cache = flags
	return flags


var _flag_cache := {}


## Recording and replay of a drive (debug only). `--record=FILE` writes the keys of a
## normal play session per game tick, with the camera and restart keys as events, when
## the window closes (and every 200 ticks); `--replay=FILE` plays it back with the
## session's flags. For a capture: `stunts --write-movie out.avi --fixed-fps 60 -- --replay=FILE`
## (Godot's Movie Maker steps a fixed time per frame, so the replay is repeatable).
var _rec_tick := 0
var _rec_inputs: Array[int] = []
var _rec_events: Array[String] = []
var _replay_flags := {}
var _replay_inputs := PackedInt32Array()
var _replay_events := {}
var _replaying := false
var _replay_end_frames := 0


func _load_replay(path: String) -> void:
	var text := FileAccess.get_file_as_string(path)
	if text.is_empty():
		push_error("Cannot read the recording %s" % path)
		return
	var changes: Array[Vector2i] = []
	var end := 0
	for line in text.split("\n", false):
		var f := line.split(" ", false)
		if f.size() == 0:
			continue
		match f[0]:
			"flag":
				var parts := line.substr(5).split("=", true, 1)
				_replay_flags[parts[0]] = parts[1] if parts.size() > 1 else true
			"i":
				changes.append(Vector2i(int(f[1]), int(f[2])))
			"e":
				_replay_events[int(f[1])] = _replay_events.get(int(f[1]), "") + f[2]
			"end":
				end = int(f[1])
	_replay_inputs.resize(end)
	var value := 0
	var at := 0
	for t in end:
		while at < changes.size() and changes[at].x <= t:
			value = changes[at].y
			at += 1
		_replay_inputs[t] = value
	_replaying = true


func _rec_event(code: String) -> void:
	if Debug.ENABLED and _flags().has("record"):
		_rec_events.append("e %d %s" % [_rec_tick, code])


## The text of the recording: the session's flags, input changes, events and the length.
func _rec_save() -> void:
	var flags := _flags()
	if not (Debug.ENABLED and flags.has("record")) or _replaying:
		return
	var lines: PackedStringArray = ["# stunts recording v1, 20 ticks per second"]
	for name in flags:
		if name != "record" and name != "replay":
			lines.append("flag %s" % name if flags[name] is bool else "flag %s=%s" % [name, flags[name]])
	var last := -1
	for t in _rec_inputs.size():
		if _rec_inputs[t] != last:
			last = _rec_inputs[t]
			lines.append("i %d %d" % [t, last])
	lines.append_array(_rec_events)
	lines.append("end %d" % _rec_inputs.size())
	var file := FileAccess.open(flags["record"], FileAccess.WRITE)
	if file != null:
		file.store_string("\n".join(lines) + "\n")


func _exit_tree() -> void:
	_rec_save()


func _notification(what: int) -> void:
	if what == NOTIFICATION_WM_CLOSE_REQUEST or what == NOTIFICATION_PREDELETE:
		_rec_save()


func _build_labels() -> void:
	for row in Track.SIZE:
		for col in Track.SIZE:
			var t := _terrain_at(col, row)
			if t != 0 and t < TrackObjects.TERRAIN.size():
				var tl := Label3D.new()
				tl.text = "T%02X %s" % [t, TrackObjects.TERRAIN[t][0]]
				tl.billboard = BaseMaterial3D.BILLBOARD_ENABLED
				tl.no_depth_test = true
				tl.pixel_size = 0.03
				tl.font_size = 48
				tl.outline_size = 12
				tl.modulate = Color(1, 1, 0.4)
				tl.position = Vector3((col + 0.5) * TILE, 10.0, -(row + 0.5) * TILE)
				add_child(tl)
			var id := _item_at(col, row)
			if id == 0 or id >= FILLER_MIN or id >= TrackObjects.TABLE.size():
				continue
			var obj: Array = TrackObjects.TABLE[id]
			var label := Label3D.new()
			label.text = "%02X %s" % [id, obj[0]]
			label.billboard = BaseMaterial3D.BILLBOARD_ENABLED
			label.no_depth_test = true
			label.fixed_size = false
			label.pixel_size = 0.03
			label.font_size = 48
			label.outline_size = 12
			var x := col + 0.5 + (0.5 if obj[4] & 2 else 0.0)
			var z := row + 0.5 - (0.5 if obj[4] & 1 else 0.0)
			label.position = Vector3(x * TILE, 14.0, -z * TILE)
			add_child(label)


## Flies the camera around the map's hill in steps, saving a numbered frame at
## each step plus a contact sheet, to check the scene from many angles.
func _capture_sequence(dir: String) -> void:
	DirAccess.make_dir_recursive_absolute(dir)
	var center := Vector3(9.5 * TILE, 4.0, -14.0 * TILE)
	var frames := 16
	var images: Array[Image] = []
	for i in frames:
		var t := float(i) / frames
		var angle := t * TAU
		var radius := (22.0 - 14.0 * absf(sin(t * PI))) * TILE
		var height := 6.0 + 30.0 * absf(sin(t * PI * 2.0))
		var pos := center + Vector3(sin(angle) * radius, height, cos(angle) * radius)
		camera.position = pos
		camera.look_at(center)
		await get_tree().process_frame
		await get_tree().process_frame
		var img := get_viewport().get_texture().get_image()
		img.save_png("%s/frame_%02d.png" % [dir, i])
		images.append(img)
	var cols := 4
	var cell := Vector2i(480, 270)
	var sheet := Image.create(cols * cell.x, ((frames + cols - 1) / cols) * cell.y, false, Image.FORMAT_RGB8)
	for i in frames:
		var small: Image = images[i].duplicate()
		small.resize(cell.x, cell.y, Image.INTERPOLATE_BILINEAR)
		small.convert(Image.FORMAT_RGB8)
		sheet.blit_rect(small, Rect2i(Vector2i.ZERO, cell), Vector2i((i % cols) * cell.x, (i / cols) * cell.y))
	sheet.save_png("%s/sheet.png" % dir)


func _set_camera(pos: Vector3, yaw: float, pitch: float) -> void:
	camera.position = pos
	_yaw = yaw
	_pitch = pitch
	_roll = 0.0
	camera.rotation = Vector3(_pitch, _yaw, _roll)


## Tiles are addressed by column (east) and row (north), both from 0. The
## item grid is stored with row 0 first, the terrain grid with row 29 first.
func _setup_drive(dir: String, car_id: String) -> void:
	var car_dir := StuntsData.car_dir(dir, car_id)
	var car := CarData.load_car(car_dir, car_id)
	var shape := StuntsData.load_car_shape(car_dir, car_id)
	if car == null or shape == null:
		push_error("Cannot load car %s" % car_id)
		return
	_sim = CarSim.new(car)
	var pre := ResFile.load_file(dir.path_join("GAME.PRE"))
	if pre != null and pre.chunks.has("wall"):
		_sim.track_map = TrackMap.create(track, pre.chunks["wall"], pre.chunks["plan"])
		_build_signs()
		_build_truck()
	_car_node = MeshInstance3D.new()
	add_child(_car_node)
	_car_shape = shape
	_car_ground_offset = CarGround.offset(shape)
	_wheel_shape = CarWheelShape.new(shape)
	_make_car_visuals(_car_node, shape)
	var flags := _flags()
	# restunts.c sets cameramode 0 (first person) and the dashboard at every race start
	_set_camera_mode(0)
	if flags.has("place"):
		# --place=tile_x,tile_row_north,heading_degrees (0 = north, positive turns left): start there instead
		_start_place = flags["place"].split_floats(",")
	_status = Label.new()
	_status.position = Vector2(12, 56)
	_status.add_theme_font_size_override("font_size", 28)
	_status.add_theme_color_override("font_color", Color.WHITE)
	_status.add_theme_color_override("font_outline_color", Color.BLACK)
	_status.add_theme_constant_override("outline_size", 8)
	_help.get_parent().add_child(_status)
	for k in 4:
		var piece_shape := StuntsData.load_car_chunk(car_dir, car_id, "exp%d" % k)
		if piece_shape != null:
			_car_debris_meshes.append(meshes.build(piece_shape, 0, false))
	_dashboard = Dashboard.load_for(car_dir, car_id, car)
	_build_explosion()
	_apply_view()
	if pre != null and pre.chunks.has("crak") and pre.chunks.has("cinf"):
		_crack = WindscreenCrack.parse(pre.chunks["crak"], pre.chunks["cinf"])
	_drive = true
	_reset_car()
	_update_drive_view(1.0)
	_help.visible = false  # the game shows no text at the top of the screen
	_status.visible = false


## Puts the car where the original does: 210 units behind the start/finish tile's
## centre along its heading, and 36 units to the left of the car's line.
func _reset_car() -> void:
	var col := 15
	var row := 15
	var angle := 512
	for r in Track.SIZE:
		for c in Track.SIZE:
			var id := _item_at(c, r)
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
		_sim.set_input_mode(1)
		_sim.reset(Vector3(_start_place[0] * 1024.0, 0.0, _start_place[1] * 1024.0 - CarSim.Z_OFFSET), -deg_to_rad(_start_place[2]))
	elif _sim.track_map != null and not (Debug.ENABLED and _flags().has("no-intro")):
		_sim.begin_intro(center - fwd * 210.0 + left * 36.0, heading)
	else:
		_sim.start_waiting(center - fwd * 210.0 + left * 36.0, heading)
	_prev_pos = _sim.position
	_prev_body = _car_body()
	_prev_yaw = _sim.yaw
	_prev_basis = _sim.body_basis()
	_accum = 0.0
	_game_frame = 0
	_sim.camera.start_game()
	if Debug.ENABLED:
		# --camera=N starts in camera mode N (0-3), --dash=0 without the dashboard
		_sim.camera.mode = clampi(int(_flags().get("camera", "0")), 0, 3)
		_sim.camera.dashboard_on = _flags().get("dash", "1") != "0"
	_set_camera_mode(_sim.camera.mode)


var _car_depth_meshes: Array[ArrayMesh] = []
var _depth_wheel_mesh := ArrayMesh.new()
var _depth_lines: MeshInstance3D
var _depth_wheel_facing := -1


## The start truck (shape 111 `truk`) and its meshes by ramp angle.
var _truck_node: MeshInstance3D
var _truck_shape: StuntsShape
var _truck_meshes := {}
var _truck_angle := -1


## Called after every sim tick: the end of the start sequence moves the car.
## car_posWorld1 >> 6: the body's position in whole world units (original axes).
func _car_body() -> Vector3:
	return (_sim.wheels.body / 64.0).floor()


func _after_step() -> void:
	if _sim.teleported:
		_sim.teleported = false
		_prev_pos = _sim.position
		_prev_body = _car_body()
		_prev_yaw = _sim.yaw
		_prev_basis = _sim.body_basis()
		_refresh_camera_pose(true)
	else:
		_refresh_camera_pose(false)


## frame.c draws `truk` on the start tile while game_inputmode is 0. Its position
## is 36 units to the side and 0x1B6 behind the tile centre; the ramp's four
## vertices (8-11) are rewritten from word_44DCA each frame.
func _build_truck() -> void:
	_truck_shape = data.shapes.get("truk")
	if _truck_shape == null or _sim.track_map == null:
		return
	_truck_node = MeshInstance3D.new()
	add_child(_truck_node)
	var vm := _sim.track_map.vm
	var angle: int = vm.get_var("track_angle")
	var tile := _sim.track_map.gate_tile()
	var x := ((tile.x << 10) + 0x200
			+ BtoVm.multiply_and_scale(BtoVm.sin_fast(angle + 0x100), 0x24)
			+ BtoVm.multiply_and_scale(BtoVm.sin_fast(angle + 0x200), 0x1B6))
	var z := (((29 - tile.y) << 10) + 0x200
			+ BtoVm.multiply_and_scale(BtoVm.cos_fast(angle + 0x100), 0x24)
			+ BtoVm.multiply_and_scale(BtoVm.cos_fast(angle + 0x200), 0x1B6))
	var hill := TrackMap.PLATEAU_HEIGHT if vm.get_byte("hillFlag") != 0 else 0
	_truck_node.position = Vector3(x, hill, -z) * ShapeMesh.SCALE
	_truck_node.rotation.y = -TAU * float(angle) / 1024.0


func _update_truck() -> void:
	if _truck_node == null:
		return
	_truck_node.visible = _sim.input_mode == 0
	if not _truck_node.visible or _truck_angle == _sim.ramp_angle:
		return
	_truck_angle = _sim.ramp_angle
	if not _truck_meshes.has(_truck_angle):
		var c := BtoVm.multiply_and_scale(BtoVm.cos_fast(_truck_angle), 0x24)
		var z := BtoVm.multiply_and_scale(BtoVm.sin_fast(_truck_angle), 0x24) + 0x38
		for i in 4:
			var v := _truck_shape.verts[8 + i]
			v.x = (c - 0x24) if i < 2 else (0x24 - c)
			v.z = z
			_truck_shape.verts[8 + i] = v
		_truck_meshes[_truck_angle] = meshes.build(_truck_shape, mini(_truck_angle >> 6, 3))
	_truck_node.mesh = _truck_meshes[_truck_angle]
## --drive-shots is running the sim itself (debug only).
var _scripted := false


func _process_drive(delta: float) -> void:
	var input := 0
	if Input.is_key_pressed(KEY_UP):
		input |= CarSim.INPUT_ACCELERATE
	elif Input.is_key_pressed(KEY_DOWN):
		input |= CarSim.INPUT_BRAKE
	if Input.is_key_pressed(KEY_LEFT):
		input |= CarSim.INPUT_STEER_LEFT
	elif Input.is_key_pressed(KEY_RIGHT):
		input |= CarSim.INPUT_STEER_RIGHT
	# get_kb_or_joy_flags: Space is 0x10, Enter 0x20 (they also skip the start sequence)
	if Input.is_key_pressed(KEY_SPACE):
		input |= 0x10
	if Input.is_key_pressed(KEY_ENTER) or Input.is_key_pressed(KEY_KP_ENTER):
		input |= 0x20
	var tick := 1.0 / CarSim.TICKS_PER_SECOND
	_accum += delta
	if _replaying and _rec_tick >= _replay_inputs.size():
		_replay_end_frames += 1
		if _replay_end_frames > 20:  # a moment of the last picture, then the recording is over
			get_tree().quit()
		_accum = 0.0
	while _accum >= tick:
		if _replaying:
			if _rec_tick >= _replay_inputs.size():
				_accum = 0.0
				break
			input = _replay_inputs[_rec_tick]
			for code in _replay_events.get(_rec_tick, ""):
				if _free:
					continue
				if code == "r":
					_reset_car()
				else:
					_camera_key(code)
		elif Debug.ENABLED and _flags().has("record"):
			_rec_inputs.append(input)
			if _rec_tick % 20 == 19:
				_rec_save()
		_rec_tick += 1
		_prev_pos = _sim.position
		_prev_body = _car_body()
		_prev_yaw = _sim.yaw
		_prev_basis = _sim.body_basis()
		_sim.step(input)
		_game_frame += 1
		_accum -= tick
		_after_step()
	_update_drive_view(_accum / tick)


## Draws the car interpolated between the last two ticks and puts the camera of the current mode.
func _update_drive_view(alpha: float) -> void:
	var sim_pos := _prev_pos.lerp(_sim.position, alpha)
	var pos := Vector3(sim_pos.x, sim_pos.y, -(sim_pos.z + CarSim.Z_OFFSET))
	# frame.c: the car shape is at (car_posWorld1 >> 6) minus the camera, the body, not the wheels' ground contact
	var body := _prev_body.lerp(_car_body(), alpha)
	_car_node.position = Vector3(body.x, body.y, -body.z) * ShapeMesh.SCALE
	# frame.c gives a car in water (crash state 2) no tile, so it is not drawn from outside
	_car_node.visible = _sim.crash_state != 2
	_car_node.basis = _prev_basis.slerp(_sim.body_basis(), alpha)
	# frame_hires_car_render_offset: the model's lowest point goes to the tire contact plane, then the road bias lower
	var bias := CarGround.surface_bias(_sim.surface_whl, _sim.wheels.whl1, TrackMap.GRASS)
	_car_node.position += (_car_node.basis * Vector3(0, -_car_ground_offset, 0) - Vector3(0, bias, 0)) * ShapeMesh.SCALE
	if _car_shadow != null:
		_car_shadow.update(_car_node.basis)
	if _sim.camera.mode == 0:
		# frame.c camera mode 0: the car's position plus (0, car_height - 6, 0)
		# turned with the car, looking along the car. The own car is not drawn.
		_car_node.visible = false
		# frame.c starts from car_posWorld1.ly >> 6, the body, not from the wheels' average
		var body_y := floorf(_sim.wheels.body.y / 64.0) - _sim.position.y
		var eye := pos + Vector3(0, body_y, 0) + _car_node.basis * Vector3(0, _sim.car.car_height - 6, 0)
		camera.global_transform = Transform3D(_car_node.basis, eye * ShapeMesh.SCALE)
	else:
		# modes 1-3 (frame.c): a camera position from CameraRig, aimed at the car
		if _cam_cur.is_empty():
			_refresh_camera_pose(true)
		if not _cam_cur.is_empty():  # empty for a track the original's track_setup rejects (nothing to follow)
			var from: Dictionary = _cam_prev
			var to: Dictionary = _cam_cur
			var at := Vector3(from.pos).lerp(Vector3(to.pos), alpha)
			var heading := lerp_angle(from.heading * CarWheels.UNIT, to.heading * CarWheels.UNIT, alpha)
			var tilt := lerpf(from.pitch * CarWheels.UNIT, to.pitch * CarWheels.UNIT, alpha)
			camera.basis = Basis.from_euler(Vector3(tilt, heading, 0.0), EULER_ORDER_YXZ)
			camera.position = Vector3(at.x, at.y, -at.z) * ShapeMesh.SCALE
	for i in _sign_nodes.size():
		_sign_nodes[i].visible = not _sim.signs_hit[i]
	_update_debris()
	_update_wheels()
	_update_explosion()
	_update_crack()
	_update_sinking()
	_update_dashboard()
	_update_timer()
	_update_animated()
	_update_truck()
	_update_line_visibility()
	var text := "%3d mph   tile col %d row %d (row = line of the file's item grid)" % [roundi(_sim.mph()), floori(pos.x / 1024.0), floori(-pos.z / 1024.0)]
	if _sim.crash_state == 1:
		text += "   CRASHED - Backspace to restart"
	elif _sim.crash_state == 2:
		text += "   IN THE WATER - Backspace to restart"
	_status.text = text
	_yaw = camera.rotation.y
	_pitch = camera.rotation.x
	_roll = camera.rotation.z


func _build_help() -> void:
	var layer := CanvasLayer.new()
	_help = Label.new()
	_help.text = "Up/Down: forward/back   Left/Right: turn (Shift: strafe)   A/S: roll   W/R: tilt up/down   Z/C: up/down\nMouse drag: look   wheel: forward/back   PageUp/PageDown: speed   Ctrl: faster   1 top view   2 south view   3 north view   4 ground level   H hide this"
	_help.position = Vector2(12, 8)
	_help.add_theme_color_override("font_color", Color.WHITE)
	_help.add_theme_color_override("font_outline_color", Color.BLACK)
	_help.add_theme_constant_override("outline_size", 6)
	layer.add_child(_help)
	add_child(layer)


func _terrain_at(col: int, row: int) -> int:
	return track.terrain[(Track.SIZE - 1 - row) * Track.SIZE + col]


func _item_at(col: int, row: int) -> int:
	return track.items[row * Track.SIZE + col]


func _build_terrain() -> void:
	for row in Track.SIZE:
		for col in Track.SIZE:
			var t := _terrain_at(col, row)
			if t == 0 or t >= TrackObjects.TERRAIN.size():
				continue
			# Elements sit on elevated land and slopes, and bring their own base.
			if _item_at(col, row) != 0 and (t == 6 or (t >= 7 and t <= 10)):
				continue
			var entry: Array = TrackObjects.TERRAIN[t]
			_place(entry[0], 0, entry[1], col + 0.5, row + 0.5, HILL_HEIGHT if t == 6 else 0.0)


## Border fences, seg003.asm (frame drawing, "Draw the fence"; the C port has the
## east 29 / south 29 corner wrong). At the highest detail level (detail_level 0)
## every tile on the map edge gets a shape: di picks fence_TrkObjCodes[di] (even
## = element 214 fenc, odd = 215 cfen, the corner) and word_3C0D6[di] (0, 0, 256,
## 256, 512, 512, 768, 768) as rotation, both at ground height.
const FENCE_ROTATION := [0, 0, 256, 256, 512, 512, 768, 768]


func _build_fences() -> void:
	var last := Track.SIZE - 1
	for row in Track.SIZE:
		for col in Track.SIZE:
			# the original's tile_south counts from the north edge (trackcenterpos[i] = (29 - i) * 1024 + 512), our row from the south
			var south := last - row
			var di := -1
			if col == 0:
				di = 7 if south == 0 else (5 if south == last else 6)
			elif col == last:
				di = 1 if south == 0 else (3 if south == last else 2)
			elif south == 0:
				di = 0
			elif south == last:
				di = 4
			if di < 0:
				continue
			var entry: Array = TrackObjects.TABLE[214] if di % 2 == 0 else TrackObjects.TERRAIN[0]
			_place(entry[0], 0, FENCE_ROTATION[di], col + 0.5, row + 0.5, 0.0)


func _build_items() -> void:
	for row in Track.SIZE:
		for col in Track.SIZE:
			var id := _item_at(col, row)
			if id == 0 or id >= FILLER_MIN or id >= TrackObjects.TABLE.size():
				continue
			var terrain := _terrain_at(col, row)
			if terrain >= 7 and terrain <= 10 and TrackObjects.TABLE[id][5] == 1:
				id = HILL_ROAD_BASE + 4 * maxi(TrackObjects.TABLE[id][3], 0) + (terrain - 7)
			var obj: Array = TrackObjects.TABLE[id]
			var height := HILL_HEIGHT if terrain == 6 else 0.0
			if terrain == 6:
				_build_hill_base(obj[4], col, row)
			_add_object(obj, col, row, height)
			var overlay: int = obj[2]
			if overlay != 0:
				# the overlay (a road under the finish line or a span, a slope under a span)
				# must sit at the same height as its neighbours or seams show at tile joins
				_add_object(_overlay_object(overlay), col, row, height)


## Overlay indexes at or past the end of the element table address the terrain
## objects, which follow it in the original's memory.
func _overlay_object(index: int) -> Array:
	if index < TrackObjects.TABLE.size():
		return TrackObjects.TABLE[index]
	var terrain: Array = TrackObjects.TERRAIN[index - TrackObjects.TABLE.size()]
	return [terrain[0], terrain[1], 0, 0, 0, 0]


## The warning signs track_setup placed; frame.c draws element 212 + type there.
func _build_signs() -> void:
	for sign_data in _sim.track_map.signs:
		var node := MeshInstance3D.new()
		node.mesh = track_meshes.get_mesh(TrackObjects.TABLE[212 + sign_data.type][0], 0)
		node.position = Vector3(sign_data.pos.x, sign_data.pos.y, -sign_data.pos.z) * ShapeMesh.SCALE
		node.rotation.y = -TAU * float(sign_data.rotation) / 1024.0
		add_child(node)
		_sign_nodes.append(node)
	for i in Debris.SLOTS:
		var piece := MeshInstance3D.new()
		piece.visible = false
		add_child(piece)
		_debris_nodes.append(piece)


func _build_explosion() -> void:
	var layer := CanvasLayer.new()
	layer.layer = 0
	_explosion_sprite = TextureRect.new()
	_explosion_sprite.expand_mode = TextureRect.EXPAND_IGNORE_SIZE
	_explosion_sprite.stretch_mode = TextureRect.STRETCH_SCALE
	_explosion_sprite.texture_filter = CanvasItem.TEXTURE_FILTER_NEAREST
	_explosion_sprite.mouse_filter = Control.MOUSE_FILTER_IGNORE
	_explosion_sprite.visible = false
	layer.add_child(_explosion_sprite)
	_crack_sprite = TextureRect.new()
	_crack_sprite.expand_mode = TextureRect.EXPAND_IGNORE_SIZE
	_crack_sprite.stretch_mode = TextureRect.STRETCH_SCALE
	_crack_sprite.texture_filter = CanvasItem.TEXTURE_FILTER_NEAREST
	_crack_sprite.mouse_filter = Control.MOUSE_FILTER_IGNORE
	_crack_sprite.visible = false
	layer.add_child(_crack_sprite)
	_sink_rect = ColorRect.new()
	_sink_rect.color = meshes.material_color(100)  # skybox_wat_color: word 0xC8 of the material color list
	_sink_rect.mouse_filter = Control.MOUSE_FILTER_IGNORE
	_sink_rect.visible = false
	layer.add_child(_sink_rect)
	_timer_font = GameFont.load_file(data_dir.path_join("FONTLED.FNT"))
	_timer_sprite = TextureRect.new()
	_timer_sprite.expand_mode = TextureRect.EXPAND_IGNORE_SIZE
	_timer_sprite.stretch_mode = TextureRect.STRETCH_SCALE
	_timer_sprite.texture_filter = CanvasItem.TEXTURE_FILTER_NEAREST
	_timer_sprite.mouse_filter = Control.MOUSE_FILTER_IGNORE
	_timer_sprite.visible = false
	layer.add_child(_timer_sprite)
	_seatbelt_sprite = TextureRect.new()
	_seatbelt_sprite.expand_mode = TextureRect.EXPAND_IGNORE_SIZE
	_seatbelt_sprite.stretch_mode = TextureRect.STRETCH_SCALE
	_seatbelt_sprite.texture_filter = CanvasItem.TEXTURE_FILTER_NEAREST
	_seatbelt_sprite.mouse_filter = Control.MOUSE_FILTER_IGNORE
	_seatbelt_sprite.visible = false
	layer.add_child(_seatbelt_sprite)
	_seatbelt_font = GameFont.load_file(data_dir.path_join("FONTDEF.FNT"))
	var game_pre := ResFile.load_file(data_dir.path_join("GAME.PRE"))
	if game_pre != null and game_pre.chunks.has("epre"):
		_seatbelt_text = game_pre.chunks["epre"].get_string_from_ascii()
	if _dashboard != null:
		# the dashboard's palette indices go through a palette lookup, drawn nearest-neighbour
		var shader := Shader.new()
		shader.code = """
shader_type canvas_item;
uniform sampler2D palette : filter_nearest;
void fragment() {
	vec4 t = texture(TEXTURE, UV);
	float index = floor(t.r * 255.0 + 0.5);
	COLOR = vec4(texture(palette, vec2((index + 0.5) / 256.0, 0.5)).rgb, t.a);
}
"""
		var palette := Image.create(256, 1, false, Image.FORMAT_RGBA8)
		for i in 256:
			palette.set_pixel(i, 0, data.palette[i])
		var material := ShaderMaterial.new()
		material.shader = shader
		material.set_shader_parameter("palette", ImageTexture.create_from_image(palette))
		_dash_sprite = TextureRect.new()
		_dash_sprite.expand_mode = TextureRect.EXPAND_IGNORE_SIZE
		_dash_sprite.stretch_mode = TextureRect.STRETCH_SCALE
		_dash_sprite.texture_filter = CanvasItem.TEXTURE_FILTER_NEAREST
		_dash_sprite.mouse_filter = Control.MOUSE_FILTER_IGNORE
		_dash_sprite.material = material
		_dash_sprite.visible = false
		layer.add_child(_dash_sprite)
	add_child(layer)


## The race timer (frame.c, seg003.asm): while racing (game_inputmode not 0), in every camera
## mode, intro_draw_text puts "mm:ss" of the elapsed frames in FONTLED at (0x8C, roofbmpheight + 2),
## first in colour 0 one pixel right and down, then in dialog_fnt_colour (15). Drawn into a small
## picture whose top left is that spot, nearest-neighbour in original pixels.
func _update_timer() -> void:
	if _timer_sprite == null or _timer_font == null:
		return
	_timer_sprite.visible = false
	_seatbelt_sprite.visible = false
	if _sim.input_mode == 0:
		# draw_ingame_text: while waiting at the start line (not during the start sequence, which
		# is replay mode 1) the "epre" text of GAME.PRE, centred by font_op2_alt, at y 0x5A in FONTDEF
		if not _sim.intro_active and _seatbelt_font != null and _seatbelt_text != "":
			var width := _seatbelt_font.text_width(_seatbelt_text)
			var x := (320 - width) >> 1  # sar of (320 - width) rounded towards zero
			_show_text(_seatbelt_sprite, _seatbelt_font, _seatbelt_text, x, 0x5A)
		return
	var text := GameFont.format_time(_sim.game_frame, CarSim.TICKS_PER_SECOND)
	_show_text(_timer_sprite, _timer_font, text, 0x8C, (_dashboard.roof_height if _dashboard != null else 0) + 2)


## intro_draw_text: `text` at (x, y) of the 320x200 picture, colour 0 one pixel right and down
## first, then dialog_fnt_colour (15). Drawn into a small picture, nearest-neighbour.
func _show_text(sprite: TextureRect, font: GameFont, text: String, x: int, y: int) -> void:
	var w := font.text_width(text) + 2
	var h := font.height() + 2
	var key := "%s|%d|%d" % [text, x, y]
	if sprite.get_meta("key", "") != key:
		sprite.set_meta("key", key)
		var idx := Image.create(w, h, false, Image.FORMAT_LA8)
		font.draw_text(idx, text, 1, 1, 0)
		font.draw_text(idx, text, 0, 0, 15)
		var img := Image.create(w, h, false, Image.FORMAT_RGBA8)
		for py in h:
			for px in w:
				var t := idx.get_pixel(px, py)
				if t.a > 0.5:
					img.set_pixel(px, py, data.palette[roundi(t.r * 255.0)])
		sprite.texture = ImageTexture.create_from_image(img)
	var view := get_viewport().get_visible_rect().size
	var px := _original_pixel()
	sprite.size = Vector2(w * px.x, h * px.y)
	sprite.position = Vector2((view.x - 320.0 * px.x) / 2.0 + x * px.x, y * px.y)
	sprite.visible = true


## The original draws in 320x200 pixels that the monitor stretches to 4:3, so
## one of its pixels is vh / 240 wide and vh / 200 tall here.
func _original_pixel() -> Vector2:
	var vh := get_viewport().get_visible_rect().size.y
	return Vector2(vh / 240.0, vh / 200.0)


## The car's rectangle in original pixels as transformed_shape_op builds it
## (seg006.asm): it starts inverted (cliprect_unk) and grows to the projected
## vertices of every drawn polygon (two-sided or facing the camera,
## is_facing_camera), +1 on the right and bottom, and for each wheel to both cap
## centres plus or minus the nearer cap's larger radius + 1. Clipped to the view.
func _car_screen_rect() -> Rect2i:
	var px := _original_pixel()
	var view := get_viewport().get_visible_rect().size
	var to_world := _car_node.global_transform
	var lo := Vector2i(9999, 9999)
	var hi := Vector2i(-1, -1)
	for prim in _car_shape.prims:
		var is_wheel: bool = prim.type == StuntsShape.PRIM_WHEEL
		if not is_wheel and (prim.type < 3 or prim.type > 10):
			continue
		var pts: Array[Vector2i] = []
		var behind := false
		for index in prim.indices:
			var w: Vector3 = to_world * ShapeMesh._to_godot(_car_shape.verts[index])
			if camera.is_position_behind(w):
				behind = true
				break
			var p := camera.unproject_position(w)
			pts.append(Vector2i(floori(p.x / px.x), floori(p.y / px.y)))
		if behind:
			continue
		if is_wheel:
			var d0 := pts[2] - pts[1]
			var d1 := pts[0] - pts[1]
			var near := 0 if d0.x * d1.y - d1.x * d0.y > 0 else 3
			var radius := maxi(roundi(Vector2(pts[near] - pts[near + 1]).length()), roundi(Vector2(pts[near] - pts[near + 2]).length())) + 1
			for c in [pts[0], pts[3]]:
				lo = lo.min(c - Vector2i(radius, radius))
				hi = hi.max(c + Vector2i(radius, radius) + Vector2i.ONE)
			continue
		if not (prim.flags & StuntsShape.PRIM_FLAG_TWOSIDED):
			var a := pts[0] - pts[1]
			var b := pts[2] - pts[1]
			if b.x * a.y - a.x * b.y <= 0:
				continue
		for p in pts:
			lo = lo.min(p)
			hi = hi.max(p + Vector2i.ONE)
	if lo.x > hi.x:
		return Rect2i()
	var clip := Rect2i(0, 0, ceili(view.x / px.x), 200)
	return Rect2i(lo, hi - lo).intersection(clip)


## frame.c, camera mode 0: after a crash (flag 1) init_crak draws the cracks in
## the windscreen, more of them as the frames since the crash (game_frame -
## game_pEndFrame) go by. The 3D view is the whole 320x200 picture here (no
## dashboard), drawn in the middle 4:3 of the window.
func _update_crack() -> void:
	if _crack_sprite == null:
		return
	_crack_sprite.visible = false
	if _sim.camera.mode != 0 or _crack == null or _sim.crash_state != 1:
		return
	var count := _crack.line_count(_sim.game_frame - _sim.crash_frame, CarSim.TICKS_PER_SECOND)
	if count != _crack_shown:
		_crack_shown = count
		var rows := _view_rows()
		_crack_sprite.texture = ImageTexture.create_from_image(_crack.render(count, rows.x, rows.y, data.palette[15], data.palette[0]))
	var view := get_viewport().get_visible_rect().size
	var px := _original_pixel()
	_crack_sprite.size = Vector2(WindscreenCrack.WIDTH * px.x, WindscreenCrack.HEIGHT * px.y)
	_crack_sprite.position = Vector2((view.x - _crack_sprite.size.x) / 2.0, 0.0)
	_crack_sprite.visible = true


## frame.c, camera mode 0: with the car in water (flag 2) do_sinking fills the
## 3D view with the water colour from the bottom up, rows = height * frames / (4 *
## framespersec) with the frames since the crash capped at 4 * framespersec, so
## the screen is full after 4 seconds. The view is 200 original rows here (no dashboard).
func _update_sinking() -> void:
	if _sink_rect == null:
		return
	_sink_rect.visible = false
	if _sim.camera.mode != 0 or _sim.crash_state != 2:
		return
	var limit := CarSim.TICKS_PER_SECOND * 4
	var frames := mini(_sim.game_frame - _sim.crash_frame, limit)
	var view_rows := _view_rows()
	var rows := view_rows.y * frames / limit
	if rows <= 0:
		return
	var view := get_viewport().get_visible_rect().size
	var px := _original_pixel()
	_sink_rect.position = Vector2(0.0, (view_rows.x + view_rows.y - rows) * px.y)
	_sink_rect.size = Vector2(view.x, rows * px.y)
	_sink_rect.visible = true


## frame.c: while the player car is crashed (flag 1) and drawn, ex01-ex03 cycle
## every 4 game frames (`(game_frame >> 2) % 3`) over the car. The scale is the
## larger side of the car's rectangle * 256 / the sprite's width, the anchor
## the rectangle's centre, and the sprite is clipped to the rectangle
## (shape_op_explosion, StuntsSprite.blit).
func _update_explosion() -> void:
	if _explosion_sprite == null:
		return
	_explosion_sprite.visible = false
	if _sim.crash_state != 1 or _sim.camera.mode == 0 or not data.sprites.has("ex01"):
		return
	var rect := _car_screen_rect()
	if rect.size.x <= 0 or rect.size.y <= 0:
		return
	var sprite: StuntsSprite = data.sprites["ex0%d" % ((_game_frame >> 2) % 3 + 1)]
	var scale := (maxi(rect.size.x, rect.size.y) << 8) / sprite.width
	var center := Vector2i((rect.position.x + rect.end.x) >> 1, (rect.position.y + rect.end.y) >> 1)
	var drawn := sprite.blit(scale, center.x, center.y, rect, data.palette)
	if drawn.is_empty():
		return
	var px := _original_pixel()
	var image: Image = drawn.image
	_explosion_sprite.texture = ImageTexture.create_from_image(image)
	_explosion_sprite.position = Vector2(drawn.x * px.x, drawn.y * px.y)
	_explosion_sprite.size = Vector2(image.get_width() * px.x, image.get_height() * px.y)
	_explosion_sprite.visible = true


## frame.c: a sign's pieces are drawn at the sign plus their offset (>> 6),
## turned like a car by (heading, pitch, roll) = (field_35E, field_32E, field_2FE)
## with the heading negated, in shapes exp0-exp3 (a crashed car's: the car file's).
func _update_debris() -> void:
	var d := _sim.debris
	for i in _debris_nodes.size():
		var node := _debris_nodes[i]
		if d.speed[i] == 0 or d.owner[i] == 1:  # owner 1 is the opponent, who is not here yet
			node.visible = false
			continue
		var offset := Vector3(d.offset[i]) / 64.0
		var base: Vector3
		if d.owner[i] == 0:
			if _sim.camera.mode == 0:
				# frame.c finds the player's tile only for camera modes other than 0, so the
				# car and its pieces are drawn in the same block and never from inside
				node.visible = false
				continue
			# frame.c: a crashed car's pieces fly relative to the car, in the car file's exp0-exp3
			if d.shape[i] - 4 >= _car_debris_meshes.size():
				node.visible = false
				continue
			node.mesh = _car_debris_meshes[d.shape[i] - 4]
			base = _car_node.position / ShapeMesh.SCALE * Vector3(1, 1, -1)
		else:
			node.mesh = track_meshes.get_mesh("exp%d" % d.shape[i], 0)
			base = Vector3(_sim.track_map.signs[d.owner[i] - 2].pos)
		var p := base + offset
		node.position = Vector3(p.x, p.y, -p.z) * ShapeMesh.SCALE
		node.basis = Basis(Vector3.UP, d.heading[i] * CarWheels.UNIT) * Basis(Vector3.RIGHT, d.pitch[i] * CarWheels.UNIT) * Basis(Vector3.BACK, -d.roll[i] * CarWheels.UNIT)
		node.visible = true


## Elevated land under an element, one block per tile it covers.
func _build_hill_base(span: int, col: int, row: int) -> void:
	for dc in (2 if span & 2 else 1):
		for dr in (2 if span & 1 else 1):
			_place("high", 0, 0, col + dc + 0.5, row - dr + 0.5, HILL_HEIGHT)


func _add_object(obj: Array, col: int, row: int, height: float) -> void:
	# Multi-tile elements cover the tile to the east and the next lower row,
	# so they are centered on the shared tile corner.
	var span: int = obj[4]
	var x := col + 0.5
	var z := row + 0.5
	if span & 2:
		x += 0.5
	if span & 1:
		z -= 0.5
	var node := _place(obj[0], maxi(obj[3], 0), obj[1], x, z, height, span != 0)
	if obj[3] < 0 and node != null:
		_animated.append([node, obj[0]])


## Places a shape at tile coordinates (tile units; +row is north) and a height
## in original units.
func _place(shape_name: String, paint: int, rotation: int, tile_x: float, tile_row: float, height: float, multi_tile := false) -> MeshInstance3D:
	var mesh := track_meshes.get_mesh(shape_name, paint)
	if mesh == null:
		return null
	var node := MeshInstance3D.new()
	node.mesh = mesh
	node.position = Vector3(tile_x * TILE, height * ShapeMesh.SCALE, -tile_row * TILE)
	node.rotation.y = -TAU * float(rotation) / 1024.0
	add_child(node)
	var masks := track_meshes.line_masks(shape_name)
	if not masks.is_empty():
		var groups := []
		for mask in masks:
			var lines := MeshInstance3D.new()
			lines.mesh = track_meshes.line_mesh(shape_name, paint, mask)
			node.add_child(lines)
			groups.append([mask, lines])
		_line_objects.append({"node": node, "name": shape_name, "rotation": rotation, "unk": 0x400 if multi_tile else 0x800, "groups": groups})
	return node


## Sets every animated element to the paint for the current game frame.
func _update_animated() -> void:
	var paint: int = ANIMATED_PAINT[_game_frame & 0xF]
	if paint == _shown_paint:
		return
	_shown_paint = paint
	for entry in _animated:
		entry[0].mesh = track_meshes.get_mesh(entry[1], paint)
	for object in _line_objects:
		if _animated.any(func(entry): return entry[0] == object.node):
			for group in object.groups:
				group[1].mesh = track_meshes.line_mesh(object.name, paint, group[0])


## Puts the camera in mode `mode` (0 cockpit, 1 trackside, 2 chase, 3 track camera).
func _set_camera_mode(mode: int) -> void:
	_sim.camera.mode = mode
	# the cockpit eye is only car_height - 6 units up: a 50 unit near plane cut the road away
	camera.near = 0.02 if mode == 0 else 0.5
	_refresh_camera_pose(true)
	_apply_view()


## The dashboard is up (dashb_toggle, in every camera mode, as update_frame decides the 3D view's rows).
func _dash_visible() -> bool:
	return _sim != null and _sim.camera.dashboard_on and _dashboard != null


## Remembers the camera of modes 1-3 for the tick just run; `snap` drops the previous one.
func _refresh_camera_pose(snap: bool) -> void:
	if _sim == null or _sim.track_map == null or _sim.track_map.setup_error != 0 or _sim.camera.mode == 0:
		_cam_cur = {}
		_cam_prev = {}
		return
	# a change of track camera (mode 3) is a cut in the original, not a movement: no interpolation over it
	var cut := _sim.camera.mode == 3 and _sim.camera.path_index != _cam_index
	_cam_index = _sim.camera.path_index
	_cam_prev = _cam_cur if (not snap and not cut and not _cam_cur.is_empty()) else {}
	_cam_cur = _sim.camera.pose(_sim)
	if _cam_prev.is_empty():
		_cam_prev = _cam_cur


## `handle_ingame_kb_shortcuts`: C next mode (not while the race waits to start: game_replay_mode 1),
## F1-F4 modes 0-3, D the dashboard. Recorded codes: "c", "1"-"4", "d".
func _camera_key(code: String) -> void:
	var waiting := _sim.intro_active or _sim.input_mode == 0
	match code:
		"c":
			if not waiting:
				_set_camera_mode((_sim.camera.mode + 1) % CameraRig.MODES)
		"1", "2", "3", "4":
			_set_camera_mode(int(code) - 1)
		"d":
			_sim.camera.dashboard_on = not _sim.camera.dashboard_on
			_apply_view()


## The 3D view's rows in the 320x200 picture as (top, height): rect_windshield, from
## the roof bitmap's height to the dashboard's top, or all 200 rows without a dashboard.
func _view_rows() -> Vector2i:
	if _dash_visible():
		return Vector2i(_dashboard.roof_height, _dashboard.view_bottom - _dashboard.roof_height)
	return Vector2i(0, WindscreenCrack.HEIGHT)


## restunts.c: set_projection(0x23, dashbmp_y / 6, 320, dashbmp_y) with the dashboard
## up (200 rows, 200 / 6 without). The picture's centre row is dashbmp_y / 2 and the
## vertical half-angle comes from the second argument as in set_projection
## (angle = (arg << 11) / 360 >> 1 in 1/1024 turns); the focal length in rows is
## centre * cot(angle). The window shows all 200 rows, so the camera is a frustum
## from row 0 to row 200 about that centre; the dashboard hides what lies below the
## view in the middle 4:3 (DEVIATION: left and right of it the 3D picture continues).
func _apply_view() -> void:
	if camera == null:
		return
	if _dash_visible():
		var bottom := _dashboard.view_bottom
		var angle := ((bottom / 6) << 11) / 360 >> 1
		var centre := bottom / 2.0
		var focal := centre / tan(angle * TAU / 1024.0)
		var top_tan := centre / focal
		var bottom_tan := (centre - WindscreenCrack.HEIGHT) / focal
		camera.projection = Camera3D.PROJECTION_FRUSTUM
		camera.set_frustum((top_tan - bottom_tan) * camera.near, Vector2(0.0, (top_tan + bottom_tan) * 0.5 * camera.near), camera.near, camera.far)
	else:
		camera.projection = Camera3D.PROJECTION_PERSPECTIVE
		camera.fov = ShapeMesh.CAMERA_FOV


## The dashboard overlay for the first-person view, in the middle 4:3 of the window.
func _update_dashboard() -> void:
	if _dash_sprite == null:
		return
	_dash_sprite.visible = _dash_visible()
	if not _dash_visible():
		return
	if _dashboard.update(_sim.steering_angle, _sim.speed, _sim.currpm, _sim.knob, _sim.changing_gear, _sim.gear_timer) or _dash_sprite.texture == null:
		_dash_sprite.texture = ImageTexture.create_from_image(_dashboard.image)
	var view := get_viewport().get_visible_rect().size
	var px := _original_pixel()
	_dash_sprite.size = Vector2(Dashboard.WIDTH * px.x, Dashboard.HEIGHT * px.y)
	_dash_sprite.position = Vector2((view.x - _dash_sprite.size.x) / 2.0, 0.0)


## The car goes through the depth buffer like every other shape, as the HyperVision
## renderer of Chocolate Stunts draws it: a static body mesh (braking swaps the
## backlight colour), the wheels and the lines that follow them rebuilt when they move.
func _make_car_visuals(node: MeshInstance3D, shape: StuntsShape) -> void:
	_car_depth_meshes = [meshes.build(shape, 0, false), meshes.build(shape, 0, true)]
	node.mesh = _car_depth_meshes[0]
	_depth_wheel_mesh = ArrayMesh.new()
	var wheels := MeshInstance3D.new()
	wheels.mesh = _depth_wheel_mesh
	node.add_child(wheels)
	_depth_lines = MeshInstance3D.new()
	node.add_child(_depth_lines)
	_depth_wheel_facing = -1
	_car_shadow = CarShadow.create(shape, _car_ground_offset)
	node.add_child(_car_shadow.node)


## Applies the steering and suspension to the car's wheels (vertices 8-31) and redraws what follows them.
func _update_wheels() -> void:
	if _wheel_shape == null:
		return
	var moved := _wheel_shape.update(_sim.steering_angle, _sim.wheels.rc2)
	_car_node.mesh = _car_depth_meshes[1 if _sim.is_braking else 0]
	var facing := meshes.wheel_facing(_car_shape, _car_node.global_transform, camera)
	if moved or facing != _depth_wheel_facing:
		_depth_wheel_facing = facing
		meshes.update_wheels(_depth_wheel_mesh, _car_shape, 0, facing)
		_depth_lines.mesh = meshes.build_lines(_car_shape, 0)


## Which lines show from this view (transformed_shape_op): beyond 2 * unk from the
## camera only those whose cull mask has the bit of the view sector, closer all.
func _update_line_visibility() -> void:
	var view := camera.global_transform
	var eye := Vector3(view.origin.x, view.origin.y, -view.origin.z) / ShapeMesh.SCALE
	var right := Vector3(view.basis.x.x, view.basis.x.y, -view.basis.x.z)
	var forward := Vector3(-view.basis.z.x, -view.basis.z.y, view.basis.z.z)
	for object in _line_objects:
		var p: Vector3 = object.node.position
		var relative := Vector3(p.x, p.y, -p.z) / ShapeMesh.SCALE - eye
		var limit: int = object.unk * 2
		var in_object: Vector3 = (Basis(Vector3.UP, -TAU * float(object.rotation) / 1024.0) * forward * 4096.0).floor()
		var mask := 0xFFFFFFFF
		if (in_object.y <= 0.0 or relative.y >= 0.0) and (limit <= absf(relative.dot(right)) or limit <= absf(relative.dot(forward))):
			mask = 0x80000000 >> _view_sector(in_object)
		for group in object.groups:
			group[1].visible = (group[0] & mask) != 0


## vector_op_unk2: the 0-31 sector a view direction falls in.
func _view_sector(v: Vector3) -> int:
	var x := int(v.x)
	var y := int(v.y)
	var z := int(v.z)
	if BtoVm.polar_radius(absi(x), absi(z)) < absi(y):
		if y < 0:
			return 0x1E
		if y > 0:
			return 0x1F
	var angle := -BtoVm.polar_angle(z, -x)
	if angle < 0:
		angle += 0x400
	return (0x0F if y > 0 else 0) + (((angle << 4) - angle) >> 10)


## Arrow keys only: Up/Down move forward and back, Left/Right turn. Shift
## switches to strafing (Left/Right) and height (Up/Down); Ctrl held flies FAST_FACTOR
## times faster. Page Up/Down double or halve the speed.
func _process(delta: float) -> void:
	if _scripted:
		return
	if _drive and not _free:
		_process_drive(delta)
	else:
		_process_free(delta)


func _process_free(delta: float) -> void:
	# debug only (Debug.ENABLED): the animations keep their game rate here
	var tick := 1.0 / CarSim.TICKS_PER_SECOND
	_accum += delta
	while _accum >= tick:
		_game_frame += 1
		_accum -= tick
	_update_animated()
	_update_line_visibility()
	_update_wheels()
	# Up/Down fly forward and back along the view, Left/Right yaw (strafe with Shift held),
	# A/S roll left and right, W/R tilt up and down, Z/C elevate up and down
	var side := _key_axis(KEY_LEFT, KEY_RIGHT)
	var strafing := Input.is_key_pressed(KEY_SHIFT)
	var move := Vector3(side if strafing else 0.0, _key_axis(KEY_C, KEY_Z), _key_axis(KEY_UP, KEY_DOWN))
	var turn := 0.0 if strafing else side
	var roll := _key_axis(KEY_S, KEY_A)  # A banks left (positive Z rotation)
	var tilt := _key_axis(KEY_R, KEY_W)
	if roll != 0.0 or tilt != 0.0 or turn != 0.0:
		_yaw -= turn * LOOK_KEY_SPEED * delta
		_roll += roll * LOOK_KEY_SPEED * delta
		_pitch = clampf(_pitch + tilt * LOOK_KEY_SPEED * delta, -PI / 2, PI / 2)
		camera.rotation = Vector3(_pitch, _yaw, _roll)
	if move == Vector3.ZERO:
		return
	var basis := camera.global_transform.basis
	var boost := FAST_FACTOR if Input.is_key_pressed(KEY_CTRL) else 1.0  # holding Ctrl flies faster
	camera.position += (basis.x * move.x + Vector3.UP * move.y + basis.z * move.z) * _speed * boost * delta


func _key_axis(neg: Key, pos: Key) -> float:
	return float(Input.is_key_pressed(pos)) - float(Input.is_key_pressed(neg))


func _unhandled_input(event: InputEvent) -> void:
	if _drive and not _free and event is InputEventMouse:
		return  # the mouse only flies the free camera, never the car's view
	if event is InputEventMouseMotion and event.button_mask != 0:
		_yaw -= event.relative.x * 0.004
		_pitch = clampf(_pitch - event.relative.y * 0.004, -PI / 2, PI / 2)
		camera.rotation = Vector3(_pitch, _yaw, _roll)
	elif event is InputEventMouseButton and event.pressed:
		var forward := -camera.global_transform.basis.z
		if event.button_index == MOUSE_BUTTON_WHEEL_UP:
			camera.position += forward * WHEEL_STEP
		elif event.button_index == MOUSE_BUTTON_WHEEL_DOWN:
			camera.position -= forward * WHEEL_STEP
	elif event is InputEventKey and event.pressed and not event.echo:
		match event.keycode:
			KEY_1:  # straight down over the middle of the map
				_set_camera(Vector3(15 * TILE, 330, -15 * TILE), 0.0, -PI / 2)
			KEY_2:  # oblique from the south
				_set_camera(Vector3(15 * TILE, 90, 12 * TILE), 0.0, -0.7)
			KEY_3:  # oblique from the north, facing south
				_set_camera(Vector3(15 * TILE, 90, -42 * TILE), PI, -0.7)
			KEY_4:  # low, ground level
				_set_camera(Vector3(15 * TILE, 8, 4 * TILE), 0.0, -0.1)
			KEY_F:
				if _drive and Debug.ENABLED:
					_free = not _free
					_refresh_camera_pose(true)
			KEY_C, KEY_D, KEY_F1, KEY_F2, KEY_F3, KEY_F4:
				if _drive and not _free and not _replaying:
					var code: String = {KEY_C: "c", KEY_D: "d", KEY_F1: "1", KEY_F2: "2", KEY_F3: "3", KEY_F4: "4"}[event.keycode]
					_rec_event(code)
					_camera_key(code)
			KEY_BACKSPACE:
				if _drive and not _replaying:
					_rec_event("r")
					_reset_car()
			KEY_PAGEUP:
				_speed *= 2.0
			KEY_PAGEDOWN:
				_speed /= 2.0
			KEY_H:
				if not _drive:  # the game itself has no help text; H only toggles the debug views' key list
					_help.visible = not _help.visible


## The shader of the horizon: `Horizon.plan` says which part of the 3D view is sky and ground and how the
## skyline strips sit on it; this draws it per pixel in the original's 320x200 picture (columns vh / 240
## wide, rows vh / 200 tall, the 4:3 picture in the middle of the window, the panorama continuing to the sides).
const SKY_SHADER := """
shader_type canvas_item;
uniform sampler2D pano : filter_nearest, repeat_disable;
uniform vec4 sky_col;
uniform vec4 grd_col;
uniform vec2 view_size = vec2(1920.0, 1080.0);
uniform float col_px = 1.0;
uniform float row_px = 1.0;
uniform int mode = 0;
uniform int skyheight = 0;
uniform int slices = 1;
uniform int y0 = 0;
uniform int dy = 0;
uniform vec2 p1 = vec2(0.0);
uniform vec2 p2 = vec2(0.0);
uniform float param = 1.0;
uniform int heading = 0;
uniform int pano_h = 1;
vec4 strips(int col, int row, int sh) {
	int tr = row - sh + pano_h;
	if (tr < 0) {
		return sky_col;
	}
	float pc = mod(float(col - heading - 512), 1024.0);
	vec4 t = texelFetch(pano, ivec2(int(pc), tr), 0);
	return t.a > 0.5 ? vec4(t.rgb, 1.0) : sky_col;
}
void fragment() {
	vec2 px = FRAGCOORD.xy;
	float ox = 160.0 + (px.x - view_size.x * 0.5) / col_px;
	float oy = px.y / row_px;
	int col = int(floor(ox));
	int row = int(floor(oy));
	vec4 c = sky_col;
	if (mode == 1) {
		c = grd_col;
	} else if (mode == 2) {
		c = row >= skyheight ? grd_col : strips(col, row, skyheight);
	} else if (mode == 3) {
		int i = 0;
		for (int k = 0; k < 32; k++) {
			if (k >= slices - 1) {
				i = slices - 1;
				break;
			}
			if (col < (320 * (k + 1)) / slices) {
				i = k;
				break;
			}
		}
		if (col < 0) {
			i = 0;
		}
		float t = float(dy) * float(i) / float(slices);
		int sh = y0 + int(trunc(t));
		c = row >= sh ? grd_col : strips(col, row, sh);
	} else if (mode == 4) {
		c = row < skyheight ? grd_col : sky_col;
	} else if (mode == 5) {
		vec2 q = vec2(float(col) + 0.5, float(row) + 0.5);
		float side = (p2.x - p1.x) * (q.y - p1.y) - (p2.y - p1.y) * (q.x - p1.x);
		c = side * param < 0.0 ? grd_col : sky_col;
	}
	COLOR = vec4(c.rgb, 1.0);
}
"""


func _build_sky(flags: Dictionary) -> void:
	_horizon = Horizon.load_dir(data_dir, track.skybox, data.palette)
	if _horizon == null:
		push_error("Cannot load the scenery file of skybox %d" % track.skybox)
		return
	var shader := Shader.new()
	shader.code = SKY_SHADER
	_sky_material = ShaderMaterial.new()
	_sky_material.shader = shader
	_sky_material.set_shader_parameter("sky_col", meshes.material_color(17))
	_sky_material.set_shader_parameter("grd_col", meshes.material_color(16))
	_sky_material.set_shader_parameter("pano", ImageTexture.create_from_image(_horizon.panorama))
	_sky_material.set_shader_parameter("pano_h", _horizon.max_height)
	# drawn behind the 3D scene: the environment's canvas background (layers up to -1)
	var layer := CanvasLayer.new()
	layer.layer = -1
	var rect := ColorRect.new()
	rect.set_anchors_preset(Control.PRESET_FULL_RECT)
	rect.material = _sky_material
	layer.add_child(rect)
	add_child(layer)
	_world_env.environment.background_mode = Environment.BG_CANVAS
	_world_env.environment.canvas_max_layer = -1
	for i in 8:
		var cloud := MeshInstance3D.new()
		cloud.visible = false
		add_child(cloud)
		_cloud_nodes.append(cloud)
	_cloud_random = (randi() & 0xFFFF) << 3
	if Debug.ENABLED and flags.has("cloud-random"):
		_cloud_random = int(flags["cloud-random"])  # --cloud-random=N: run_game_random, to see the same clouds again
	RenderingServer.frame_pre_draw.connect(_update_sky)


## skybox_op and the 8 cloud shapes of frame.c for this frame's camera. The camera's heading, pitch and roll
## in the original's units and signs (checked by tools/test_sky.gd against the original's camera matrix).
## The roll counts only between 2 and 0x3FE (car_rot_z_3); the angles are whole units as in the original.
func _update_sky() -> void:
	if _horizon == null or camera == null or not is_inside_tree():
		return
	var euler := camera.global_basis.get_euler(EULER_ORDER_YXZ)
	var u := 1024.0 / TAU
	var heading := roundi(euler.y * u) & 0x3FF
	var pitch := roundi(euler.x * u)
	var roll := roundi(-euler.z * u) & 0x3FF
	if roll <= 1 or roll >= 0x3FF:
		roll = 0
	var cam_y := floori(camera.global_position.y / ShapeMesh.SCALE)
	var view := _view_rows()
	var rows: int = _dashboard.view_bottom if _dash_visible() else WindscreenCrack.HEIGHT
	var plan := Horizon.plan(cam_y, pitch, roll, view.x, view.x + view.y, rows)
	var size := get_viewport().get_visible_rect().size
	_sky_material.set_shader_parameter("view_size", size)
	_sky_material.set_shader_parameter("col_px", size.y / 240.0)
	_sky_material.set_shader_parameter("row_px", size.y / 200.0)
	_sky_material.set_shader_parameter("heading", heading)
	_sky_material.set_shader_parameter("param", float(plan.param))
	var modes := {"sky": 0, "ground": 1, "flat": 2, "steps": 3, "ground_above": 4, "line": 5}
	_sky_material.set_shader_parameter("mode", modes[plan.mode])
	_sky_material.set_shader_parameter("skyheight", plan.skyheight)
	if plan.mode == "steps":
		_sky_material.set_shader_parameter("slices", plan.slices)
		_sky_material.set_shader_parameter("y0", plan.y0)
		_sky_material.set_shader_parameter("dy", plan.dy)
	if plan.mode == "line":
		_sky_material.set_shader_parameter("p1", plan.p1)
		_sky_material.set_shader_parameter("p2", plan.p2)
	# frame.c draws the clouds only at the highest detail level, which is the only one here
	for node in _cloud_nodes:
		node.visible = false
	var clouds := Horizon.clouds(cam_y, heading, pitch, roll, _cloud_random)
	for i in clouds.size():
		var node := _cloud_nodes[i]
		node.mesh = track_meshes.get_mesh(clouds[i].shape, 0)
		# the shape is turned by the same matrix as its position (heading cancels), original axes -> Godot's (x, y, -z).
		# It is placed CLOUD_SCALE times as far and as big, which looks the same, so that the camera's far plane does not cut it.
		var bx := _to_godot(Horizon.level_matrix_apply(_to_godot(Vector3.RIGHT), pitch, roll))
		var by := _to_godot(Horizon.level_matrix_apply(_to_godot(Vector3.UP), pitch, roll))
		var bz := _to_godot(Horizon.level_matrix_apply(_to_godot(Vector3.BACK), pitch, roll))
		var local := Transform3D(Basis(bx, by, bz) * CLOUD_SCALE, _to_godot(clouds[i].pos) * ShapeMesh.SCALE * CLOUD_SCALE)
		node.global_transform = camera.global_transform * local
		node.visible = node.mesh != null


const CLOUD_SCALE := 9.0


func _to_godot(v: Vector3) -> Vector3:
	return Vector3(v.x, v.y, -v.z)
