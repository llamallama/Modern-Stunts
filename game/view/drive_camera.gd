class_name DriveCamera
extends RefCounted
## The drive view's camera: modes 0 cockpit, 1 trackside, 2 chase, 3 track
## camera, then plugin cameras on C; rig.mode holds a plugin camera's `like`.

var _view: TrackView
## Modes 1-3's pose after the last two ticks, to interpolate between them.
var _cam_prev := {}
var _cam_cur := {}
var _cam_index := -1  # the track camera (CameraRig.paths) of the current pose
## An index of ViewRegistry.cameras, -1 the original's mode.
var plugin_camera := -1


func _init(view: TrackView) -> void:
	_view = view


func set_mode(mode: int) -> void:
	var host := _view.plugins
	if host != null and host.joined("camera_mode"):
		mode = clampi(int(host.filter_hook("camera_mode", mode, [_view.seat])), 0, CameraRig.MODES - 1)
	plugin_camera = -1
	_view.rig.mode = mode
	# the cockpit eye is only car_height - 6 up: a far near plane cuts the road
	_view.camera.near = 0.02 if mode == 0 else 0.5
	refresh_pose(true)
	apply_view()


## dashb_toggle, in every mode; the original draws none for the opponent.
func dash_visible() -> bool:
	return _view.race != null and _view.rig.dashboard_on and not _view.following_other() and _view.dashboard != null


## `snap` drops the previous pose.
func refresh_pose(snap: bool) -> void:
	var race := _view.race
	var rig := _view.rig
	if race == null or race.map == null or race.map.setup_error != 0 or rig.mode == 0:
		_cam_cur = {}
		_cam_prev = {}
		return
	# a change of track camera (mode 3) is a cut: no interpolation over it
	rig.follow_source()
	var i := _view.followed_index()
	var cut := rig.mode == 3 and rig.paths[i] != _cam_index
	_cam_index = rig.paths[i]
	_cam_prev = _cam_cur if (not snap and not cut and not _cam_cur.is_empty()) else {}
	_cam_cur = rig.pose(race.cars[i], i)
	if _cam_prev.is_empty():
		_cam_prev = _cam_cur


## handle_ingame_kb_shortcuts: C (not while waiting to start), F1-F4 as
## "1"-"4", D the dashboard, T follows the opponent (followOpponentFlag).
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


## None on the direct way to a race, nor in a seat view.
func _plugin_cameras() -> Array[Dictionary]:
	return _view.views.cameras if _view.views != null and _view.leader == null else ([] as Array[Dictionary])


func set_plugin_camera(index: int) -> void:
	set_mode(int(_plugin_cameras()[index]["like"]))
	plugin_camera = index


func plugin_camera_id() -> String:
	return str(_plugin_cameras()[plugin_camera]["id"]) if plugin_camera >= 0 else ""


func plugin_camera_index(id: String) -> int:
	var cams := _plugin_cameras()
	for i in cams.size():
		if id != "" and str(cams[i]["id"]) == id:
			return i
	return -1


## run_game's h in set_projection(0x23, h / 6, 0x140, h): the dashboard's top,
## 0x97 above the replay panel (replaybar_enabled), else the whole screen.
func projection_rows() -> int:
	if dash_visible():
		return _view.dashboard.view_bottom
	if _view.panel_rows():
		return 0x97
	return WindscreenCrack.HEIGHT


## rect_windshield as (top, height) in the 320x200 picture.
func view_rows() -> Vector2i:
	if dash_visible():
		return Vector2i(_view.dashboard.roof_height, _view.dashboard.view_bottom - _view.dashboard.roof_height)
	if _view.panel_rows():
		return Vector2i(0, 0x97)  # dashbmp_y_copy above the replay panel
	return Vector2i(0, WindscreenCrack.HEIGHT)


## set_projection's half-angle (arg << 11) / 360 >> 1 about row h / 2, as a
## frustum over all 200 rows. DEVIATION: the picture continues beside the 4:3.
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


## `alpha` of the way from the last tick to this one. `pos`: the car's
## interpolated position, Godot axes in original units.
func place(alpha: float, pos: Vector3, car_basis: Basis) -> void:
	var sim := _view.followed()
	var camera := _view.camera
	if _view.rig.mode == 0:
		# frame.c mode 0: car_posWorld1.ly >> 6 (the body, not the wheels) plus
		# (0, car_height - 6, 0) turned with the car
		var body_y := floorf(sim.wheels.body.y / 64.0) - sim.position.y
		var eye := pos + Vector3(0, body_y, 0) + car_basis * Vector3(0, sim.car.car_height - 6, 0)
		camera.global_transform = Transform3D(car_basis, eye * ShapeMesh.SCALE)
	else:
		if _cam_cur.is_empty():
			refresh_pose(true)
		if not _cam_cur.is_empty():  # empty when track_setup rejected the track
			var from: Dictionary = _cam_prev
			var to: Dictionary = _cam_cur
			var at := Vector3(from.pos).lerp(Vector3(to.pos), alpha)
			var heading := lerp_angle(from.heading * CarWheels.UNIT, to.heading * CarWheels.UNIT, alpha)
			var tilt := lerpf(from.pitch * CarWheels.UNIT, to.pitch * CarWheels.UNIT, alpha)
			camera.basis = Basis.from_euler(Vector3(tilt, heading, 0.0), EULER_ORDER_YXZ)
			camera.position = Vector3(at.x, at.y, -at.z) * ShapeMesh.SCALE
	if plugin_camera >= 0:
		# the frame with the cars placed; race_frame gets it after the picture
		var cam: Dictionary = _plugin_cameras()[plugin_camera]
		var pose: Variant = PluginHost.call_as(cam["owner"], cam["place"], [_view.plugin_views.frame(false)])
		if pose is Transform3D:
			camera.global_transform = pose
