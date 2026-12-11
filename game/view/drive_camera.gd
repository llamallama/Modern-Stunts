class_name DriveCamera
extends RefCounted
## The drive view's camera: modes 0 cockpit, 1 trackside, 2 chase, 3 track
## camera, plugin cameras in a mode's place or after; rig.mode holds `like`.

var _view: TrackView
## Modes 1-3's pose after the last two ticks, to interpolate between them.
var _cam_prev := {}
var _cam_cur := {}
var _cam_index := -1  # the track camera (CameraRig.paths) of the current pose
## An index of ViewRegistry.cameras, -1 the original's mode.
var plugin_camera := -1
## The dashboard switch of each camera with one of its own, by id.
var _own_dash := {}
## The frame's fresh: the plugin camera now shown did not draw the last picture.
var fresh := true
## transformed_shape_op clips points nearer than 12 units, 0.12 in Godot.
const ORIGINAL_NEAR := 12.0 * ShapeMesh.SCALE
## Godot's widest field of view, in degrees.
const MAX_FOV := 179.0
## Godot's narrowest field of view, in degrees.
const MIN_FOV := 1.0
## The widest widen, which puts the perspective view at MAX_FOV.
const MAX_WIDEN := MAX_FOV / ShapeMesh.CAMERA_FOV
## The narrowest widen, which puts the perspective view at MIN_FOV.
const MIN_WIDEN := MIN_FOV / ShapeMesh.CAMERA_FOV
## The camera_offset hook's widen of the last picture; 1 is the original's view.
var _widen := 1.0
## The last place put the camera somewhere (not when the track was rejected).
var _placed := false


func _init(view: TrackView) -> void:
	_view = view


func set_mode(mode: int) -> void:
	_show(mode, -1)


## Mode `mode` (a plugin camera's like), drawn by camera `index` or -1.
func _show(mode: int, index: int) -> void:
	fresh = true
	var host := _view.plugins
	if host != null and host.joined("camera_mode"):
		mode = clampi(int(host.filter_hook("camera_mode", mode, [_view.seat])), 0, CameraRig.MODES - 1)
	plugin_camera = index
	_view.rig.mode = mode
	# the cockpit eye is only car_height - 6 up: a far near plane cuts the road
	_view.camera.near = 0.02 if mode == 0 else ORIGINAL_NEAR
	refresh_pose(true)
	apply_view()


## dashb_toggle, in every mode; the original draws none for the opponent.
func dash_visible() -> bool:
	return _view.race != null and _dash_on() and not _view.following_other() and _view.dashboard != null


## The current camera's switch: its own, else the original modes' one.
func _dash_on() -> bool:
	var cam := _own_dash_camera()
	if cam.is_empty():
		return _view.rig.dashboard_on
	return bool(_own_dash.get(cam["id"], cam["dashboard"]))


## The current plugin camera when it has a dashboard switch, else {}.
func _own_dash_camera() -> Dictionary:
	if plugin_camera < 0:
		return {}
	var cam: Dictionary = _plugin_cameras()[plugin_camera]
	return cam if cam.has("dashboard") else {}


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


## handle_ingame_kb_shortcuts: C (not in the intro: game_replay_mode 1), F1-F4
## as "1"-"4", D the dashboard, T follows the opponent (followOpponentFlag).
func key(code: String) -> void:
	var race := _view.race
	var rig := _view.rig
	match code:
		"c":
			if not race.state.intro_active:
				_next()
		"1", "2", "3", "4":
			var stand_in := _stand_in(int(code) - 1)
			if stand_in >= 0:
				set_plugin_camera(stand_in)
			else:
				set_mode(int(code) - 1)
		"d":
			var cam := _own_dash_camera()
			if cam.is_empty():
				rig.dashboard_on = not rig.dashboard_on
			else:
				_own_dash[cam["id"]] = not _dash_on()
			apply_view()
		"t":
			if race.opponent != null:
				_view.set_following_other(not _view.following_other())
				fresh = true
				refresh_pose(true)
				apply_view()


## None on the direct way to a race.
func _plugin_cameras() -> Array[Dictionary]:
	return _view.views.cameras if _view.views != null else ([] as Array[Dictionary])


## A camera with replays false is out while a replay or the demo plays; a
## rewind is still the drive.
func _available(cam: Dictionary) -> bool:
	return bool(cam["replays"]) or not _view.race.state.replaying or _view.race_rewinding()


## The first available camera that replaces `mode`, else -1.
func _stand_in(mode: int) -> int:
	var cams := _plugin_cameras()
	for i in cams.size():
		if int(cams[i]["replaces"]) == mode and _available(cams[i]):
			return i
	return -1


## C: modes 0-3, each mode with stand-ins swapped for them, then the other
## cameras; the step after the current one, else the first.
func _next() -> void:
	var cams := _plugin_cameras()
	var steps := []  # [_step(slot, camera), camera index or -1]
	for mode in CameraRig.MODES:
		if _stand_in(mode) < 0:
			steps.append([_step(mode, -1), -1])
	for i in cams.size():
		if _available(cams[i]):
			steps.append([_step(int(cams[i]["replaces"]), i), i])
	steps.sort_custom(func(x: Array, y: Array) -> bool: return x[0] < y[0])
	var now := _step(_view.rig.mode, -1)
	if plugin_camera >= 0:
		now = _step(int(cams[plugin_camera]["replaces"]), plugin_camera)
	var to: Array = steps[0]
	for step: Array in steps:
		if step[0] > now:
			to = step
			break
	if to[1] >= 0:
		set_plugin_camera(to[1])
	else:
		set_mode(int(to[0]) >> 10)


## A place on C: mode `slot` (-1: after mode 3), then camera `index`'s order.
static func _step(slot: int, index: int) -> int:
	return ((slot if slot >= 0 else CameraRig.MODES) << 10) + index + 1


func set_plugin_camera(index: int) -> void:
	_show(int(_plugin_cameras()[index]["like"]), index)


## At a replay's start: a camera that replays leave out gives way to its like.
func replay_started() -> void:
	if plugin_camera >= 0 and not _available(_plugin_cameras()[plugin_camera]):
		set_mode(_view.rig.mode)


func plugin_camera_id() -> String:
	return str(_plugin_cameras()[plugin_camera]["id"]) if plugin_camera >= 0 else ""


func plugin_camera_index(id: String) -> int:
	var cams := _plugin_cameras()
	for i in cams.size():
		if id != "" and str(cams[i]["id"]) == id and _available(cams[i]):
			return i
	return -1


## run_game's h in set_projection(0x23, h / 6, 0x140, h): the dashboard's top,
## 0x97 above the replay panel (replaybar_enabled), else the whole screen.
func projection_rows() -> int:
	if dash_visible():
		return _view.dashboard.view_bottom
	if _view.panel_rows():
		return 0x97
	return ViewRegistry.HEIGHT


## rect_windshield as (top, height) in the 320x200 picture.
func view_rows() -> Vector2i:
	if dash_visible():
		return Vector2i(_view.dashboard.roof_height, _view.dashboard.view_bottom - _view.dashboard.roof_height)
	if _view.panel_rows():
		return Vector2i(0, 0x97)  # dashbmp_y_copy above the replay panel
	return Vector2i(0, ViewRegistry.HEIGHT)


## set_projection's half-angle (arg << 11) / 360 >> 1 about row h / 2, as a
## frustum over all 200 rows. DEVIATION: the picture continues beside the 4:3.
func apply_view() -> void:
	var camera := _view.camera
	if camera == null:
		return
	var bottom := projection_rows()
	if bottom != ViewRegistry.HEIGHT:
		var angle := ((bottom / 6) << 11) / 360 >> 1
		var centre := bottom / 2.0
		var focal := centre / tan(angle * TAU / 1024.0)
		var top_tan := centre / focal
		var bottom_tan := (centre - ViewRegistry.HEIGHT) / focal
		camera.projection = Camera3D.PROJECTION_FRUSTUM
		camera.set_frustum((top_tan - bottom_tan) * camera.near * _widen, Vector2(0.0, (top_tan + bottom_tan) * 0.5 * camera.near) * _widen, camera.near, camera.far)
	else:
		camera.projection = Camera3D.PROJECTION_PERSPECTIVE
		camera.fov = ShapeMesh.CAMERA_FOV * _widen


## `alpha` of the way from the last tick to this one. `pos`: the car's
## interpolated position, Godot axes in original units.
func place(alpha: float, pos: Vector3, car_basis: Basis) -> void:
	var sim := _view.followed()
	var camera := _view.camera
	_placed = true
	if _view.rig.mode == 0:
		# frame.c mode 0: car_posWorld1.ly >> 6 (the body, not the wheels) plus
		# (0, car_height - 6, 0) turned with the car
		var body_y := floorf(sim.wheels.body.y / 64.0) - sim.position.y
		var eye := pos + Vector3(0, body_y, 0) + car_basis * Vector3(0, sim.car.car_height - 6, 0)
		camera.global_transform = Transform3D(car_basis, eye * ShapeMesh.SCALE)
	else:
		if _cam_cur.is_empty():
			refresh_pose(true)
		_placed = not _cam_cur.is_empty()  # empty when track_setup rejected the track
		if _placed:
			var from: Dictionary = _cam_prev
			var to: Dictionary = _cam_cur
			var at := Vector3(from.pos).lerp(Vector3(to.pos), alpha)
			var heading := lerp_angle(from.heading * CarWheels.UNIT, to.heading * CarWheels.UNIT, alpha)
			var tilt := lerpf(from.pitch * CarWheels.UNIT, to.pitch * CarWheels.UNIT, alpha)
			camera.basis = Basis.from_euler(Vector3(tilt, heading, 0.0), EULER_ORDER_YXZ)
			camera.position = Vector3(at.x, at.y, -at.z) * ShapeMesh.SCALE
	if plugin_camera >= 0:
		var cam: Dictionary = _plugin_cameras()[plugin_camera]
		var frame_with_cars_placed := _view.plugin_views.frame(false)
		var pose: Variant = PluginHost.call_as(cam["owner"], cam["place"], [frame_with_cars_placed])
		if pose is Transform3D:
			camera.global_transform = pose
			_placed = true
	fresh = false


## The camera_offset hook's turn and widen on the camera as place left it, last
## in a picture's update; the next picture places it again.
func apply_offset() -> void:
	var host := _view.plugins
	var offset := {"turn": Vector3.ZERO, "widen": 1.0}
	if host != null and host.joined("camera_offset"):
		var asked: Variant = host.filter_hook("camera_offset", offset, [_view.seat, _view.plugin_views.frame(false)])
		if asked is Dictionary:
			offset = asked
	var turn: Variant = offset.get("turn")
	if _placed and turn is Vector3 and turn.is_finite() and turn != Vector3.ZERO:
		var camera := _view.camera
		camera.global_transform = camera.global_transform * Transform3D(Basis.from_euler(turn), Vector3.ZERO)
	var widen: Variant = offset.get("widen")
	var widened := 1.0
	if (widen is float or widen is int) and is_finite(float(widen)) and float(widen) > 0.0:
		widened = clampf(float(widen), MIN_WIDEN, MAX_WIDEN)
	if widened != _widen:
		_widen = widened
		apply_view()
