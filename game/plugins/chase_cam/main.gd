extends StuntsPlugin
## Chase cameras plugin: in drives, Near and Medium trail the car in modes 1
## and 2's places, and TV is mode 3's camera without the dashboard.

## custom_camera_distance's default (dseg.asm), the original chase distance.
const ORIGINAL_DISTANCE := 0xD2
## update_frame's look point above the car (seg003.asm, add ax, 32h).
const LOOK_HEIGHT := 0x32

## Design choices: the cameras' distances, their raise in 1/1024 turns, their
## lift over the ground, how fast they catch up, and the pull-back with speed.
const CAMERAS := [
	["chase_cam.near", "Near", 1, ORIGINAL_DISTANCE],
	["chase_cam.medium", "Medium", 2, ORIGINAL_DISTANCE * 2],
]
const ELEVATION := 0x40
const CLEARANCE := 0xC
const YAW_RATE := 4.0
const HEIGHT_RATE := 5.0
const PULL_RATE := 1.5
const PULL_PER_MPH := 1.0 / 500.0
const PULL_MAX := 0.4

var _trails := {}


func _plugin_loaded() -> void:
	for c: Array in CAMERAS:
		game.views.add_camera({"id": c[0], "label": c[1], "replaces": c[2], "replays": false,
			"dashboard": false, "place": _trail.bind(c[3])}, info.id)
	game.views.add_camera({"id": "chase_cam.tv", "label": "TV", "replaces": 3, "replays": false,
		"dashboard": false, "place": _keep_original_pose}, info.id)


func _keep_original_pose(_frame: Dictionary) -> Variant:
	return null


func _trail(frame: Dictionary, distance: int) -> Transform3D:
	var seat := int(frame["seat"])
	if not _trails.has(seat):
		_trails[seat] = Trail.new()
	return (_trails[seat] as Trail).place(frame, distance)


class Trail:
	var _tick := -1
	var _followed := -1
	var _heading_last_tick := 0.0
	var _heading_this_tick := 0.0

	var _yaw := 0.0
	var _height := 0.0
	var _distance := 0.0
	var _time := 0.0
	var _respawned := -1

	func place(frame: Dictionary, distance: int) -> Transform3D:
		var car: Dictionary = frame["cars"][frame["followed"]]
		var at: Vector3 = (car["transform"] as Transform3D).origin
		var yaw := _car_yaw(frame, car)
		var pulled := distance * (1.0 + minf(absf(float(car["mph"])) * PULL_PER_MPH, PULL_MAX))
		var time := float(frame["time"])
		if frame["fresh"] or int(car["respawned"]) != _respawned:
			_start_behind(yaw, at.y, pulled)
		else:
			_catch_up(yaw, at.y, pulled, time - _time)
		_time = time
		_respawned = int(car["respawned"])
		var eye := _above_ground(frame, at, _eye_behind(at))
		var target := at + Vector3(0, LOOK_HEIGHT * ShapeMesh.SCALE, 0)
		return Transform3D(Basis.looking_at(target - eye, Vector3.UP), eye)

	func _car_yaw(frame: Dictionary, car: Dictionary) -> float:
		var tick := int(frame["tick"])
		if tick != _tick or frame["followed"] != _followed:
			var next_tick: bool = tick == _tick + 1 and frame["followed"] == _followed
			_heading_last_tick = _heading_this_tick if next_tick else float(car["heading"])
			_heading_this_tick = float(car["heading"])
			_tick = tick
			_followed = frame["followed"]
		return lerp_angle(_heading_last_tick, _heading_this_tick, float(frame["alpha"]))

	func _start_behind(yaw: float, height: float, distance: float) -> void:
		_yaw = yaw
		_height = height
		_distance = distance

	func _catch_up(yaw: float, height: float, distance: float, seconds: float) -> void:
		_yaw = lerp_angle(_yaw, yaw, 1.0 - exp(-YAW_RATE * seconds))
		_height = lerpf(_height, height, 1.0 - exp(-HEIGHT_RATE * seconds))
		_distance = lerpf(_distance, distance, 1.0 - exp(-PULL_RATE * seconds))

	func _eye_behind(at: Vector3) -> Vector3:
		var raised := Basis(Vector3.RIGHT, -ELEVATION * TAU / 1024.0) * Vector3(0, 0, _distance)
		var behind := Basis(Vector3.UP, -_yaw) * raised * ShapeMesh.SCALE
		return Vector3(at.x, _height, at.z) + behind

	func _above_ground(frame: Dictionary, at: Vector3, eye: Vector3) -> Vector3:
		var from_car_or_eye := Vector3(eye.x, maxf(eye.y, at.y), eye.z)
		var ground: float = (frame["ground"] as Callable).call(from_car_or_eye)
		eye.y = maxf(eye.y, ground + CLEARANCE * ShapeMesh.SCALE)
		return eye
