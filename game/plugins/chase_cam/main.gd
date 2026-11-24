extends StuntsPlugin
## Chase cameras plugin: in drives, three cameras that trail behind the car.
## Near takes mode 1's place, and Medium and Far take mode 2's.

## [id, label, replaced mode, distance behind, eye height], original units.
const CAMERAS := [
	["chase_cam.near", "Near", 1, 150, 70],
	["chase_cam.medium", "Medium", 2, 260, 100],
	["chase_cam.far", "Far", 2, 420, 140],
]
## The point looked at, above the car (update_frame looks 0x32 above).
const LOOK_HEIGHT := 50
## How fast each part catches up, per second: heading, height, distance.
const YAW_RATE := 4.0
const HEIGHT_RATE := 5.0
const PULL_RATE := 1.5
## Extra distance per mph, as a share of the camera's distance, and its cap.
const PULL_PER_MPH := 1.0 / 500.0
const PULL_MAX := 0.4
## A longer gap between pictures (another camera, a pause off) snaps.
const SNAP_GAP := 0.25

## The followed car's heading at the last two ticks, to interpolate.
var _tick := -1
var _heading := [0.0, 0.0]
var _car := -1
## The trailing camera: heading, eye height, distance, race time.
var _yaw := 0.0
var _height := 0.0
var _distance := 0.0
var _time := -1.0


func _plugin_loaded() -> void:
	for c: Array in CAMERAS:
		game.views.add_camera({"id": c[0], "label": c[1], "replaces": c[2], "replays": false,
			"dashboard": false, "place": _place.bind(c[3], c[4])}, info.id)


func _place(frame: Dictionary, distance: int, height: int) -> Transform3D:
	var car: Dictionary = frame["cars"][frame["followed"]]
	var heading := float(car["heading"])
	var tick := int(frame["tick"])
	var same_car: bool = frame["followed"] == _car
	if tick != _tick or not same_car:
		# anything but the same car's next tick snaps: a jump, a restart
		var step: bool = tick == _tick + 1 and same_car
		_heading = [_heading[1] if step else heading, heading]
		_tick = tick
		_car = frame["followed"]
	var yaw := lerp_angle(_heading[0], _heading[1], float(frame["alpha"]))
	var at: Vector3 = (car["transform"] as Transform3D).origin
	var time := float(frame["time"])
	var dt := time - _time
	var far := distance * (1.0 + minf(absf(float(car["mph"])) * PULL_PER_MPH, PULL_MAX))
	if dt < 0.0 or dt > SNAP_GAP or not same_car:
		_yaw = yaw
		_height = at.y
		_distance = far
		dt = 0.0
	_time = time
	_yaw = lerp_angle(_yaw, yaw, 1.0 - exp(-YAW_RATE * dt))
	_height = lerpf(_height, at.y, 1.0 - exp(-HEIGHT_RATE * dt))
	_distance = lerpf(_distance, far, 1.0 - exp(-PULL_RATE * dt))
	var behind := Basis(Vector3.UP, -_yaw) * Vector3(0, 0, _distance) * ShapeMesh.SCALE
	var eye := Vector3(at.x, _height + height * ShapeMesh.SCALE, at.z) + behind
	var target := at + Vector3(0, LOOK_HEIGHT * ShapeMesh.SCALE, 0)
	return Transform3D(Basis.looking_at(target - eye, Vector3.UP), eye)
