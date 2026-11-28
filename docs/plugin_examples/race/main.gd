extends StuntsPlugin
## Race example: hold N for nitro, 1.5 times the engine's power for five
## seconds a race. The Grip option sets every car's grip.

const ACTION := "nitro.fire"
## Design choices: the power while nitro burns, where 256 is the car's own,
## and the seconds of nitro in a race.
const POWER := 384
const SECONDS := 5


## What a rewind or a restart puts back, through race.add_state.
class Tank:
	extends RefCounted
	var ticks_left := 0


var _tank := Tank.new()


func _plugin_loaded() -> void:
	if not input.add_action(ACTION, {"label": "Nitro", "keys": ["N"], "pad": ["face_right"]}):
		fail("the action %s is taken, or the plugin bits are used up" % ACTION)
		return
	race.add_state(_tank)
	race.wrap_routine("update_car_speed", _speed)


func _sim_reset(sim: SimApi) -> void:
	_tank.ticks_left = SECONDS * sim.fps()
	@warning_ignore("integer_division")
	var grip := int(settings.value("grip")) * 256 / 100
	for car in 2:
		sim.set_grip(car, grip)


func _speed(sim: SimApi, car: CarSim, keys: int, original: Callable) -> void:
	if car.number == 0 and _tank.ticks_left > 0 and sim.held(ACTION):
		_tank.ticks_left -= 1
		sim.set_power(0, POWER, 1)
	original.call(car, keys)
