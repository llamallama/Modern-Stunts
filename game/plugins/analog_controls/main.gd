extends StuntsPlugin
## Analog controls plugin: a stick steers each human's car to its angle via
## upd_statef20_from_steer_input, and the triggers scale its engine and brakes
## via update_car_speed. The options steering and pedals switch each part.

const STEER_BITS := 8
const PEDAL_BITS := 6
const TOP := (1 << PEDAL_BITS) - 1
## The tick values' ids, per player.
const STEER := ["analog_controls.steer", "analog_controls.steer2"]
const THROTTLE := ["analog_controls.throttle", "analog_controls.throttle2"]
const BRAKE := ["analog_controls.brake", "analog_controls.brake2"]
## The dead zone options, per player.
const STICK_ZONE := ["stick_dead_zone", "stick_dead_zone2"]
const TRIGGER_ZONE := ["trigger_dead_zone", "trigger_dead_zone2"]

## Action -> the action that mirrors it, as of input.revision() _mirrors_at.
var _mirrors := {}
var _mirrors_at := -1


func _plugin_loaded() -> void:
	race.wrap_routine("upd_statef20_from_steer_input", _analog_steer)
	race.wrap_routine("update_car_speed", _pedals)
	for player in 2:
		var added := input.add_tick_value(STEER[player], STEER_BITS)
		added = input.add_tick_value(THROTTLE[player], PEDAL_BITS) and added
		added = input.add_tick_value(BRAKE[player], PEDAL_BITS) and added
		if not added:
			fail("a tick value id is taken or the plugin bits are used up")
			return


## Each player's dead zones on their own Controls page.
func _menus_ready(menus: MenusApi) -> void:
	for player in 2:
		_add_zone(menus, player, STICK_ZONE[player], "Stick", "steering")
		_add_zone(menus, player, TRIGGER_ZONE[player], "Trigger", "pedals")


func _add_zone(menus: MenusApi, seat: int, option: String, what: String, part: String) -> void:
	menus.add_entry("controls", "analog_controls." + option, {"seat": seat,
		"label": func() -> String: return "%s dead zone: %d%%" % [what, dead_zone(option)],
		"greyed": func() -> bool: return not settings.value(part),
		"run": func(_menu: ControlsMenu) -> Variant:
			var spec := settings.spec_of(option)
			var low := int(spec.get("min", 0))
			var step := int(spec.get("step", 5))
			var span := int(spec.get("max", 50)) - low + step
			settings.set_value(option, low + (dead_zone(option) - low + step) % span)
			return null})


func dead_zone(option: String) -> int:
	return int(settings.value(option))


## Tick values: steering 128 + the stick (-127 to 127), each pedal how far down
## (0 to TOP); 0 means no stick, or a part that is switched off.
func _input_frame(_feed: InputFeedApi, _delta: float) -> void:
	var reading := not input.capturing()
	var steering := reading and bool(settings.value("steering"))
	var pedals := reading and bool(settings.value("pedals"))
	for player in 2:
		var steer := 0
		var throttle := 0
		var brake := 0
		if steering:
			steer = _steer_value(_action("race_right", player), STICK_ZONE[player])
		if pedals:
			throttle = _pedal_value(_action("race_accelerate", player), TRIGGER_ZONE[player])
			brake = _pedal_value(_action("race_brake", player), TRIGGER_ZONE[player])
		input.set_tick_value(STEER[player], steer)
		input.set_tick_value(THROTTLE[player], throttle)
		input.set_tick_value(BRAKE[player], brake)


func _steer_value(action: String, option: String) -> int:
	if action == "" or not input.has_stick(action):
		return 0
	return 128 + roundi(input.stick(action, dead_zone(option) / 100.0) * 127.0)


func _pedal_value(action: String, option: String) -> int:
	if action == "":
		return 0
	return roundi(maxf(input.stick(action, dead_zone(option) / 100.0), 0.0) * TOP)


## Player 1's `action`, or player 2's copy of it; "" for none.
func _action(action: String, player: int) -> String:
	if player == 0:
		return action
	if input.revision() != _mirrors_at:
		_mirrors.clear()
		for a in input.actions_in(""):
			var of := str(input.spec_of(a).get("mirrors", ""))
			if of != "" and not _mirrors.has(of):
				_mirrors[of] = a
		_mirrors_at = input.revision()
	return _mirrors.get(action, "")


## A pedal pressed too lightly to hold its action still starts a waiting race.
func _race_input(keys: int, sim: SimView) -> int:
	if keys & (CarSim.INPUT_ACCELERATE | CarSim.INPUT_BRAKE) != 0:
		return keys
	if sim.tick_value(THROTTLE[0]) > 0:
		return keys | CarSim.INPUT_ACCELERATE
	if sim.tick_value(BRAKE[0]) > 0:
		return keys | CarSim.INPUT_BRAKE
	return keys


## This tick's value of `ids` for `car`'s player; 0 for the computer driver.
static func _tick_value(sim: SimApi, ids: Array, car: CarSim) -> int:
	if car.is_opponent and not car.human:
		return 0
	return sim.tick_value(ids[1 if car.is_opponent else 0])


## Steps the wheel to the target as a held key does (CarSim.steer_pull and
## steer_clamp); no stick, or a car out of the race, leaves the original.
func _analog_steer(sim: SimApi, car: CarSim, steer: int, original: Callable) -> void:
	var raw := _tick_value(sim, STEER, car)
	if raw == 0 or raw == 128 or car.crash_state != 0:
		original.call(car, steer)
		return
	_steer_toward(car, (raw - 128) * 0xF0 / 127)


static func _steer_toward(car: CarSim, target: int) -> void:
	var di := car.steering_angle
	if di == target:
		return
	var si := car.steer_clamp(car.steer_pull(1 if target > di else 2))
	di = mini(di + si, target) if si > 0 else maxi(di + si, target)
	car.steering_angle = clampi(di, -0xF0, 0xF0)


## A pedal part way down scales the engine or brakes for this tick. A pedal
## fully up leaves its key's bit. Accelerate beats brake, as with the keys.
## A crashed or finished car keeps the brake that player_op forces.
func _pedals(sim: SimApi, car: CarSim, keys: int, original: Callable) -> void:
	var throttle_down := _tick_value(sim, THROTTLE, car)
	var brake_down := _tick_value(sim, BRAKE, car)
	if (throttle_down == 0 and brake_down == 0) or car.crash_state != 0:
		original.call(car, keys)
		return
	var throttle := _scale(throttle_down, keys & CarSim.INPUT_ACCELERATE != 0)
	var brake := _scale(brake_down, keys & CarSim.INPUT_BRAKE != 0)
	keys &= ~(CarSim.INPUT_ACCELERATE | CarSim.INPUT_BRAKE)
	if throttle > 0:
		keys |= CarSim.INPUT_ACCELERATE
		if throttle < 256:
			sim.set_power(car.number, (car.power_scale * throttle) >> 8, 1)
	elif brake > 0:
		keys |= CarSim.INPUT_BRAKE
		if brake < 256:
			sim.set_brakes(car.number, (car.brake_scale * brake) >> 8, 1)
	original.call(car, keys)


## A pedal as a scale out of 256: how far it is down, else the key's 0 or 256.
static func _scale(down: int, key: bool) -> int:
	if down == 0:
		return 256 if key else 0
	return (down * 256 + TOP / 2) / TOP
