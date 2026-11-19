class_name DriveCamera
extends RefCounted
## The drive view's camera in the original's four modes (0 cockpit, 1 trackside, 2 chase, 3 track camera):
## the mode keys, the camera pose of modes 1-3 interpolated between ticks, and the frustum the dashboard sets.
## Plugin cameras (ViewRegistry.cameras, not in the original) come after mode 3 on C: each acts as the
## original mode it is `like` (race.camera.mode holds that, never a plugin camera), and its place(frame)
## puts the camera after that mode's placement. Without plugin cameras C goes 0, 1, 2, 3, 0 as before.
## The mode and dashboard are the view's camera settings (TrackView.rig: the race's CameraRig, or a
## split screen's second view's own); a second view has no plugin cameras.

var _view: TrackView
## The camera of modes 1-3 (CameraRig.pose) after the last tick and the one before, so that it can be
## interpolated like the car (the original draws once per tick).
var _cam_prev := {}
var _cam_cur := {}
var _cam_index := -1  # the track camera (CameraRig.path_index) the current pose belongs to
## The plugin camera in use (an index of ViewRegistry.cameras), -1 the original's mode.
var plugin_camera := -1


func _init(view: TrackView) -> void:
	_view = view


## Puts the camera in mode `mode` (0 cockpit, 1 trackside, 2 chase, 3 track camera). A race with a
## human opponent (split screen) skips the chase camera, whose replay panel settings are the race's
## alone: mode 3 in its place, so C goes from 1 to 3 and F3 is F4.
func set_mode(mode: int) -> void:
	var race := _view.race
	if mode == 2 and race != null and race.opponent != null and race.opponent.human:
		mode = 3
	plugin_camera = -1
	_view.rig.mode = mode
	# the cockpit eye is only car_height - 6 units up: a 50 unit near plane cut the road away
	_view.camera.near = 0.02 if mode == 0 else 0.5
	refresh_pose(true)
	apply_view()


## The dashboard is up (dashb_toggle, in every camera mode, as update_frame decides the 3D view's rows;
## not while following the opponent, whose dashboard the original does not draw).
func dash_visible() -> bool:
	return _view.race != null and _view.rig.dashboard_on and not _view.following_other() and _view.dashboard != null


## Remembers the camera of modes 1-3 for the tick just run; `snap` drops the previous one.
func refresh_pose(snap: bool) -> void:
	var race := _view.race
	var rig := _view.rig
	if race == null or race.map == null or race.map.setup_error != 0 or rig.mode == 0:
		_cam_cur = {}
		_cam_prev = {}
		return
	# a change of track camera (mode 3) is a cut in the original, not a movement: no interpolation over it
	rig.follow_source()
	var i := _view.followed_index()
	var cut := rig.mode == 3 and rig.paths[i] != _cam_index
	_cam_index = rig.paths[i]
	_cam_prev = _cam_cur if (not snap and not cut and not _cam_cur.is_empty()) else {}
	_cam_cur = rig.pose(race.cars[i], i)
	if _cam_prev.is_empty():
		_cam_prev = _cam_cur


## `handle_ingame_kb_shortcuts`: C next mode (not while the race waits to start: game_replay_mode 1),
## F1-F4 modes 0-3, D the dashboard, T follows the opponent and back (followOpponentFlag, only with an
## opponent). Recorded codes: "c", "1"-"4", "d", "t".
func key(code: String) -> void:
	var race := _view.race
	var rig := _view.rig
	var waiting := race.state.intro_active or (race.state.input_mode == 0 and not race.state.replaying)
	match code:
		"c":
			if not waiting:
				var cams := _plugin_cameras()
				if plugin_camera >= 0 and plugin_camera + 1 < cams.size():
					set_plugin_camera(plugin_camera + 1)
				elif plugin_camera < 0 and rig.mode == CameraRig.MODES - 1 and not cams.is_empty():
					set_plugin_camera(0)
				else:
					set_mode(0 if plugin_camera >= 0 else (rig.mode + 1) % CameraRig.MODES)
		"1", "2", "3", "4":
			set_mode(int(code) - 1)
		"d":
			rig.dashboard_on = not rig.dashboard_on
			apply_view()
		"t":
			if race.opponent != null:
				_view.set_following_other(not _view.following_other())
				refresh_pose(true)
				apply_view()


## The plugins' cameras (none on the direct way to a race, nor in a split screen's second view).
func _plugin_cameras() -> Array[Dictionary]:
	return _view.views.cameras if _view.views != null and _view.leader == null else ([] as Array[Dictionary])


## Plugin camera `index` (ViewRegistry.cameras) in use, as the original mode it is like.
func set_plugin_camera(index: int) -> void:
	set_mode(int(_plugin_cameras()[index]["like"]))
	plugin_camera = index


## The plugin camera's id, "" with the original's.
func plugin_camera_id() -> String:
	return str(_plugin_cameras()[plugin_camera]["id"]) if plugin_camera >= 0 else ""


## The index of plugin camera `id` in ViewRegistry.cameras, -1 when there is none.
func plugin_camera_index(id: String) -> int:
	var cams := _plugin_cameras()
	for i in cams.size():
		if id != "" and str(cams[i]["id"]) == id:
			return i
	return -1


## run_game: the rows set_projection(0x23, h / 6, 0x140, h) is set with: the dashboard's top, or 0x97
## above the replay panel (replaybar_enabled) without the dashboard, else the whole screen.
func projection_rows() -> int:
	if dash_visible():
		return _view.dashboard.view_bottom
	if _view.panel_rows():
		return 0x97
	return WindscreenCrack.HEIGHT


## The 3D view's rows in the 320x200 picture as (top, height): rect_windshield, from
## the roof bitmap's height to the dashboard's top, or all 200 rows without a dashboard.
func view_rows() -> Vector2i:
	if dash_visible():
		return Vector2i(_view.dashboard.roof_height, _view.dashboard.view_bottom - _view.dashboard.roof_height)
	if _view.panel_rows():
		return Vector2i(0, 0x97)  # dashbmp_y_copy above the replay panel
	return Vector2i(0, WindscreenCrack.HEIGHT)


## restunts.c: set_projection(0x23, dashbmp_y / 6, 320, dashbmp_y) with the dashboard
## up (200 rows, 200 / 6 without). The picture's centre row is dashbmp_y / 2 and the
## vertical half-angle comes from the second argument as in set_projection
## (angle = (arg << 11) / 360 >> 1 in 1/1024 turns); the focal length in rows is
## centre * cot(angle). The window shows all 200 rows, so the camera is a frustum
## from row 0 to row 200 about that centre; the dashboard hides what lies below the
## view in the middle 4:3 (DEVIATION: left and right of it the 3D picture continues).
func apply_view() -> void:
	var camera := _view.camera
	if camera == null:
		return
	var bottom := projection_rows()
	if bottom != WindscreenCrack.HEIGHT:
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


## Puts the camera of the current mode for a picture `alpha` of the way from the last tick to the
## current one. `pos` is the car's interpolated position (Godot axes, original units), `car_basis` its turn.
func place(alpha: float, pos: Vector3, car_basis: Basis) -> void:
	var sim := _view.followed()
	var camera := _view.camera
	if _view.rig.mode == 0:
		# frame.c camera mode 0: the car's position plus (0, car_height - 6, 0)
		# turned with the car, looking along the car.
		# frame.c starts from car_posWorld1.ly >> 6, the body, not from the wheels' average
		var body_y := floorf(sim.wheels.body.y / 64.0) - sim.position.y
		var eye := pos + Vector3(0, body_y, 0) + car_basis * Vector3(0, sim.car.car_height - 6, 0)
		camera.global_transform = Transform3D(car_basis, eye * ShapeMesh.SCALE)
	else:
		# modes 1-3 (frame.c): a camera position from CameraRig, aimed at the car
		if _cam_cur.is_empty():
			refresh_pose(true)
		if not _cam_cur.is_empty():  # empty for a track the original's track_setup rejects (nothing to follow)
			var from: Dictionary = _cam_prev
			var to: Dictionary = _cam_cur
			var at := Vector3(from.pos).lerp(Vector3(to.pos), alpha)
			var heading := lerp_angle(from.heading * CarWheels.UNIT, to.heading * CarWheels.UNIT, alpha)
			var tilt := lerpf(from.pitch * CarWheels.UNIT, to.pitch * CarWheels.UNIT, alpha)
			camera.basis = Basis.from_euler(Vector3(tilt, heading, 0.0), EULER_ORDER_YXZ)
			camera.position = Vector3(at.x, at.y, -at.z) * ShapeMesh.SCALE
	if plugin_camera >= 0:
		# the frame as it stands before the camera (the cars placed); race_frame gets it after the picture
		var pose: Variant = (_plugin_cameras()[plugin_camera]["place"] as Callable).call(_view.plugin_views.frame(false))
		if pose is Transform3D:
			camera.global_transform = pose
