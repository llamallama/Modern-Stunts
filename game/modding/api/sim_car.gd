extends RefCounted
## A read-only view of one race car with CarSim's names; a write warns and
## changes nothing. Units are in docs/plugins/simulation.md.

var _car: CarSim
var _plugin_id: String

## 0 the player, 1 the opponent.
var number: int:
	get:
		return _car.number
	set(_value):
		_read_only("number")
var human: bool:
	get:
		return _car.human
	set(_value):
		_read_only("human")
var automatic: bool:
	get:
		return _car.automatic
	set(_value):
		_read_only("automatic")
var respawns: bool:
	get:
		return _car.respawns
	set(_value):
		_read_only("respawns")
## The drawn place: z less CarSim.Z_OFFSET.
var position: Vector3:
	get:
		return _car.position
	set(_value):
		_read_only("position")
## The body's place in 1/64 units.
var body: Vector3:
	get:
		return _car.wheels.body
	set(_value):
		_read_only("body")
var pitch: float:
	get:
		return _car.pitch
	set(_value):
		_read_only("pitch")
var roll: float:
	get:
		return _car.roll
	set(_value):
		_read_only("roll")
var rot_x: int:
	get:
		return _car.wheels.rot_x
	set(_value):
		_read_only("rot_x")
var rot_z: int:
	get:
		return _car.wheels.rot_z
	set(_value):
		_read_only("rot_z")
var angle_z: int:
	get:
		return _car.angle_z
	set(_value):
		_read_only("angle_z")
var speed: int:
	get:
		return _car.speed
	set(_value):
		_read_only("speed")
var speed2: int:
	get:
		return _car.speed2
	set(_value):
		_read_only("speed2")
var currpm: int:
	get:
		return _car.currpm
	set(_value):
		_read_only("currpm")
var max_rpm: int:
	get:
		return _car.car.max_rpm
	set(_value):
		_read_only("max_rpm")
var current_gear: int:
	get:
		return _car.current_gear
	set(_value):
		_read_only("current_gear")
var changing_gear: bool:
	get:
		return _car.changing_gear
	set(_value):
		_read_only("changing_gear")
var gear_ratio: int:
	get:
		return _car.gear_ratio
	set(_value):
		_read_only("gear_ratio")
var on_ground: bool:
	get:
		return _car.on_ground
	set(_value):
		_read_only("on_ground")
var landed_tick: int:
	get:
		return _car.landed_tick
	set(_value):
		_read_only("landed_tick")
var crash_state: int:
	get:
		return _car.crash_state
	set(_value):
		_read_only("crash_state")
var surface_whl: Array[int]:
	get:
		return _car.surface_whl.duplicate()
	set(_value):
		_read_only("surface_whl")
var respawn_tick: int:
	get:
		return _car.respawn_tick
	set(_value):
		_read_only("respawn_tick")
var penalty: int:
	get:
		return _car.guide.penalty
	set(_value):
		_read_only("penalty")


func _init(car: CarSim, plugin_id: String) -> void:
	_car = car
	_plugin_id = plugin_id


## The last path piece reached; TrackGuide.NONE for the computer driver.
func path_piece() -> int:
	return _car.path_piece()


## Start line crossings so far: 0 on the first lap.
func lap() -> int:
	return _car.lap()


## The guide point the car steers for: {piece, step, point}; {} for none yet.
func guide_target() -> Dictionary:
	return _car.guide_target()


## True while the car waits after a crash for a respawn (sim.set_respawns).
func waits_respawn() -> bool:
	return Race.waits_respawn(_car)


func _read_only(member: String) -> void:
	push_warning("%ssim: SimCar.%s is read-only" % [PluginHost.tag(_plugin_id), member])
