extends StuntsPlugin
## Reverse plugin (sim): a driven car stopped in 1st shifts into reverse while
## brake is held. Reverse is gear 0: the neutral knob place and 1st's ratio.
## In reverse the pedals swap and the car travels backwards.

const PEDALS := CarSim.INPUT_ACCELERATE | CarSim.INPUT_BRAKE
const SHIFTS := CarSim.INPUT_SHIFT_UP | CarSim.INPUT_SHIFT_DOWN
const REVERSE := 0
## Inside every wrap of order 0 and above, so it swaps the pedals they made.
const ORDER := -1


func _plugin_loaded() -> void:
	race.wrap_routine("update_car_speed", _speed, ORDER)


## Reverse pulls as 1st does; the original never reaches gear 0.
func _car_data(data: CarData, _car_id: String, _role: String) -> CarData:
	data.gear_ratios[REVERSE] = data.gear_ratios[1]
	return data


func _speed(sim: SimApi, car: CarSim, keys: int, original: Callable) -> void:
	if (car.is_opponent and not car.human) or car.crash_state != 0:
		original.call(car, keys)
		return
	var pedal := keys & PEDALS
	if _can_shift(car):
		if car.current_gear == 1 and pedal == CarSim.INPUT_BRAKE:
			_shift(sim, car, REVERSE)
		elif car.current_gear == REVERSE and pedal == CarSim.INPUT_ACCELERATE:
			_shift(sim, car, 1)
	if car.current_gear != REVERSE:
		original.call(car, keys)
		return
	keys &= ~(PEDALS | SHIFTS)
	if pedal == CarSim.INPUT_ACCELERATE:
		keys |= CarSim.INPUT_BRAKE
	elif pedal == CarSim.INPUT_BRAKE:
		keys |= CarSim.INPUT_ACCELERATE
	original.call(car, keys)


## Stopped with the rear wheels down and no shift under way.
static func _can_shift(car: CarSim) -> bool:
	var rear := car.surface_whl[2] + car.surface_whl[3]
	return car.speed == 0 and car.speed2 == 0 and rear != 0 and not car.changing_gear


## A shift with the knob's animation, and the travel direction set.
static func _shift(sim: SimApi, car: CarSim, gear: int) -> void:
	sim.set_backwards(car.number, gear == REVERSE)
	sim.shift_gear(car.number, gear)
