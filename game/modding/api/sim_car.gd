extends RefCounted
## A read-only view of one race car with CarSim's names. A write warns and
## changes nothing. Units are in docs/plugins/simulation.md.

var _car: CarSim
var _plugin_id: String

## 0 the player, 1 the opponent.
var number: int:
	get:
		return _car.number
	set(_value):
		_read_only("number")
## True when a second player drives this car, the opponent's.
var human: bool:
	get:
		return _car.human
	set(_value):
		_read_only("human")
## True for an automatic gear box.
var automatic: bool:
	get:
		return _car.automatic
	set(_value):
		_read_only("automatic")
## True when a plugin puts this car back after a crash (sim.set_respawns).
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
## The body's tilt in radians, positive nose up.
var pitch: float:
	get:
		return _car.pitch
	set(_value):
		_read_only("pitch")
## The body's roll in radians, negative when the left side is higher.
var roll: float:
	get:
		return _car.roll
	set(_value):
		_read_only("roll")
## The body's pitch in 1/1024 turns, positive nose up.
var rot_x: int:
	get:
		return _car.wheels.rot_x
	set(_value):
		_read_only("rot_x")
## The body's roll in 1/1024 turns.
var rot_z: int:
	get:
		return _car.wheels.rot_z
	set(_value):
		_read_only("rot_z")
## The body's turn against the wheels during a large slide.
var angle_z: int:
	get:
		return _car.angle_z
	set(_value):
		_read_only("angle_z")
## The speed, 256 per mph.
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
## The engine's rpm.
var currpm: int:
	get:
		return _car.currpm
	set(_value):
		_read_only("currpm")
## The car's highest rpm.
var max_rpm: int:
	get:
		return _car.car.max_rpm
	set(_value):
		_read_only("max_rpm")
## The gear, 0 for neutral.
var current_gear: int:
	get:
		return _car.current_gear
	set(_value):
		_read_only("current_gear")
## True during a gear change.
var changing_gear: bool:
	get:
		return _car.changing_gear
	set(_value):
		_read_only("changing_gear")
## The current gear's ratio.
var gear_ratio: int:
	get:
		return _car.gear_ratio
	set(_value):
		_read_only("gear_ratio")
## True while some wheel touches the ground.
var on_ground: bool:
	get:
		return _car.on_ground
	set(_value):
		_read_only("on_ground")
## The tick of the last hard landing. -1 for none.
var landed_tick: int:
	get:
		return _car.landed_tick
	set(_value):
		_read_only("landed_tick")
## 0 running, 1 crashed into something, 2 fell in water, 3 finished.
var crash_state: int:
	get:
		return _car.crash_state
	set(_value):
		_read_only("crash_state")
## Each wheel's surface (TrackMap.ROAD to WATER): front left, front right,
## rear right, rear left.
var surface_whl: Array[int]:
	get:
		return _car.surface_whl.duplicate()
	set(_value):
		_read_only("surface_whl")
## The tick of the last respawn. -1 for none.
var respawn_tick: int:
	get:
		return _car.respawn_tick
	set(_value):
		_read_only("respawn_tick")
## The penalty so far, in ticks.
var penalty: int:
	get:
		return _car.guide.penalty
	set(_value):
		_read_only("penalty")


func _init(car: CarSim, plugin_id: String) -> void:
	_car = car
	_plugin_id = plugin_id


## The last path piece reached. TrackGuide.NONE for the computer driver.
func path_piece() -> int:
	return _car.path_piece()


## Start line crossings so far: 0 on the first lap.
func lap() -> int:
	return _car.lap()


## The guide point the car steers for: {piece, step, point}. {} for none yet.
func guide_target() -> Dictionary:
	return _car.guide_target()


## True while the car waits after a crash for a respawn (sim.set_respawns).
func waits_respawn() -> bool:
	return Race.waits_respawn(_car)


func _read_only(member: String) -> void:
	push_warning("%ssim: SimCar.%s is read-only" % [PluginHost.tag(_plugin_id), member])
