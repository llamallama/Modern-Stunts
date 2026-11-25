extends StuntsPlugin
## Chase cameras plugin: in drives, Near and Medium trail the car in modes 1
## and 2's places, and TV is mode 3's camera without the dashboard.

## custom_camera_distance's default, the original chase camera's distance.
const DISTANCE := 0xD2
## [id, label, replaced mode, distance from the car], original units; the
## multiples are design choices.
const CAMERAS := [
	["chase_cam.near", "Near", 1, DISTANCE],
	["chase_cam.medium", "Medium", 2, DISTANCE * 2],
]
## The raise of the camera, in 1/1024 turns: a design choice, lower than the
## original chase camera's 0x50 (custom_camera_elevation_angle).
const ELEVATION := 0x40
## The point looked at, above the car (update_frame looks 0x32 above).
const LOOK_HEIGHT := 0x32
## The least height above the ground under the camera, as update_frame keeps
## its camera 0xC above the plane under it.
const CLEARANCE := 0xC
## Design choices, not the original's: how fast each part catches up, per
## second (heading, height, distance), and the pull-back with speed.
const YAW_RATE := 4.0
const HEIGHT_RATE := 5.0
const PULL_RATE := 1.5
const PULL_PER_MPH := 1.0 / 500.0
const PULL_MAX := 0.4

## The followed car's heading at the last two ticks, to interpolate.
var _tick := -1
var _heading := [0.0, 0.0]
var _car := -1
## The trailing camera: heading, eye height, distance, race time.
var _yaw := 0.0
var _height := 0.0
var _distance := 0.0
var _time := 0.0
## Whether one of these cameras drew the last picture, and the followed car's
## last respawn then; without either, the trailing camera starts afresh.
var _drew_last := false
var _respawned := -1


func _plugin_loaded() -> void:
	for c: Array in CAMERAS:
		game.views.add_camera({"id": c[0], "label": c[1], "replaces": c[2], "replays": false,
			"dashboard": false, "place": _place.bind(c[3])}, info.id)
	game.views.add_camera({"id": "chase_cam.tv", "label": "TV", "replaces": 3, "replays": false,
		"dashboard": false, "place": _original_pose}, info.id)


## Null keeps the pose of the replaced mode: the original's track camera.
func _original_pose(_frame: Dictionary) -> Variant:
	return null


# The game gives a camera no notice that it was switched on, so race_frame,
# which runs after each picture, says whether these cameras drew the last one.
func _race_frame(frame: Dictionary) -> void:
	_drew_last = CAMERAS.any(func(c: Array) -> bool: return c[0] == frame["plugin_camera"])


func _place(frame: Dictionary, distance: int) -> Transform3D:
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
	var pulled := distance * (1.0 + minf(absf(float(car["mph"])) * PULL_PER_MPH, PULL_MAX))
	if not _drew_last or not same_car or int(car["respawned"]) != _respawned:
		_yaw = yaw
		_height = at.y
		_distance = pulled
		dt = 0.0
	_time = time
	_respawned = int(car["respawned"])
	_yaw = lerp_angle(_yaw, yaw, 1.0 - exp(-YAW_RATE * dt))
	_height = lerpf(_height, at.y, 1.0 - exp(-HEIGHT_RATE * dt))
	_distance = lerpf(_distance, pulled, 1.0 - exp(-PULL_RATE * dt))
	# as the original chase camera: the distance along a ray raised ELEVATION
	var up := Basis(Vector3.RIGHT, -ELEVATION * TAU / 1024.0) * Vector3(0, 0, _distance)
	var behind := Basis(Vector3.UP, -_yaw) * up * ShapeMesh.SCALE
	var eye := Vector3(at.x, _height, at.z) + behind
	# probed from the car's height too, so a deck the car is on counts
	var probe := Vector3(eye.x, maxf(eye.y, at.y), eye.z)
	var lowest: float = (frame["ground"] as Callable).call(probe) + CLEARANCE * ShapeMesh.SCALE
	eye.y = maxf(eye.y, lowest)
	var target := at + Vector3(0, LOOK_HEIGHT * ShapeMesh.SCALE, 0)
	return Transform3D(Basis.looking_at(target - eye, Vector3.UP), eye)

