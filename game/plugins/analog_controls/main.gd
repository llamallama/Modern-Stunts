extends StuntsPlugin
## Analog controls plugin: a stick steers each human's car to its angle via
## upd_statef20_from_steer_input, and the triggers scale its engine and brakes
## via update_car_speed. The options steering and pedals switch each part.

const STEER_BITS := 8
const PEDAL_BITS := 6
const TOP := (1 << PEDAL_BITS) - 1
## The tick values' names, per player.
const STEER := ["analog_controls.steer", "analog_controls.steer2"]
const THROTTLE := ["analog_controls.throttle", "analog_controls.throttle2"]
const BRAKE := ["analog_controls.brake", "analog_controls.brake2"]
## The dead zone options, per player.
const STICK_ZONE := ["stick_dead_zone", "stick_dead_zone2"]
const TRIGGER_ZONE := ["trigger_dead_zone", "trigger_dead_zone2"]

## Action -> the action that mirrors it, as of InputRouter.revision _mirrors_at.
var _mirrors := {}
var _mirrors_at := -1


func _plugin_loaded() -> void:
	wrap_routine("upd_statef20_from_steer_input", _analog_steer)
	wrap_routine("update_car_speed", _pedals)
	add_hook("race_input", _race_input)
	for player in 2:
		var added := game.input.add_tick_value(STEER[player], STEER_BITS, info.id)
		added = game.input.add_tick_value(THROTTLE[player], PEDAL_BITS, info.id) and added
		added = game.input.add_tick_value(BRAKE[player], PEDAL_BITS, info.id) and added
		if not added:
			fail("a tick value name is taken or the plugin bits are used up")
			return


## Each player's dead zones on their Controls page (Menus.controls' "player").
func _menus_ready(menus: Menus) -> void:
	for player in 2:
		_add_zone(menus, player + 1, STICK_ZONE[player], "Stick", "steering")
		_add_zone(menus, player + 1, TRIGGER_ZONE[player], "Trigger", "pedals")


func _add_zone(menus: Menus, player: int, option: String, what: String, part: String) -> void:
	menus.add_control({"id": "analog_controls." + option, "player": player,
		"label": func() -> String: return "%s dead zone: %d%%" % [what, dead_zone(option)],
		"greyed": func() -> bool: return not get_option(part),
		"run": func(_menu: ControlsMenu, _config: Dictionary) -> Variant:
			var spec := info.option_spec(option)
			var low := int(spec.get("min", 0))
			var step := int(spec.get("step", 5))
			var span := int(spec.get("max", 50)) - low + step
			set_option(option, low + (dead_zone(option) - low + step) % span)
			return null})


func dead_zone(option: String) -> int:
	var spec := info.option_spec(option)
	return clampi(int(get_option(option)), int(spec.get("min", 0)), int(spec.get("max", 50)))


## Tick values: steering 128 + the stick (-127 to 127), each pedal how far down
## (0 to TOP); 0 means no stick, or a part that is switched off.
func _input_frame(input: InputRouter, _delta: float) -> void:
	var pads: Controllers = game.controllers
	var reading := pads != null and not pads.capturing
	var steering := reading and bool(get_option("steering"))
	var pedals := reading and bool(get_option("pedals"))
	for player in 2:
		var steer := 0
		var throttle := 0
		var brake := 0
		if steering:
			steer = _steer_value(pads, _action(input, "race_right", player), STICK_ZONE[player])
		if pedals:
			throttle = _pedal_value(pads, _action(input, "race_accelerate", player), TRIGGER_ZONE[player])
			brake = _pedal_value(pads, _action(input, "race_brake", player), TRIGGER_ZONE[player])
		input.set_tick_value(STEER[player], steer)
		input.set_tick_value(THROTTLE[player], throttle)
		input.set_tick_value(BRAKE[player], brake)


func _steer_value(pads: Controllers, action: String, option: String) -> int:
	if action == "":
		return 0
	var stick: Array = pads.stick(action, dead_zone(option) / 100.0)
	return 128 + roundi(float(stick[1]) * 127.0) if stick[0] else 0


func _pedal_value(pads: Controllers, action: String, option: String) -> int:
	if action == "":
		return 0
	var stick: Array = pads.stick(action, dead_zone(option) / 100.0)
	return roundi(maxf(float(stick[1]), 0.0) * TOP)


## Player 1's `action`, or player 2's copy of it; "" for none.
func _action(input: InputRouter, action: String, player: int) -> String:
	if player == 0:
		return action
	if input.revision != _mirrors_at:
		_mirrors.clear()
		for a: String in input.order:
			var of := str(input.actions[a].get("mirrors", ""))
			if of != "" and not _mirrors.has(of):
				_mirrors[of] = a
		_mirrors_at = input.revision
	return _mirrors.get(action, "")


## A pedal pressed too lightly to hold its action still starts a waiting race.
func _race_input(input: int, _tick: int) -> int:
	if input & (CarSim.INPUT_ACCELERATE | CarSim.INPUT_BRAKE) != 0:
		return input
	var bits := game.input.tick_plugin_bits
	if game.input.tick_value(THROTTLE[0], PEDAL_BITS, bits) > 0:
		return input | CarSim.INPUT_ACCELERATE
	if game.input.tick_value(BRAKE[0], PEDAL_BITS, bits) > 0:
		return input | CarSim.INPUT_BRAKE
	return input


## Whether this routine call is for a car that a person drives.
func _human(car: CarSim) -> bool:
	return (not car.is_opponent or car.human) and game != null and game.input != null


func _tick_value(names: Array, width: int, car: CarSim) -> int:
	return game.input.tick_value(names[1 if car.is_opponent else 0], width, car.state.plugin_bits)


## Steps the wheel to the target as a held key does (CarSim.steer_pull and
## steer_clamp); no stick leaves the tick to the original.
func _analog_steer(car: CarSim, steer: int, original: Callable) -> void:
	var raw := _tick_value(STEER, STEER_BITS, car) if _human(car) else 0
	if raw == 0 or raw == 128:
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
func _pedals(car: CarSim, input: int, original: Callable) -> void:
	var throttle_down := _tick_value(THROTTLE, PEDAL_BITS, car) if _human(car) else 0
	var brake_down := _tick_value(BRAKE, PEDAL_BITS, car) if _human(car) else 0
	if throttle_down == 0 and brake_down == 0:
		original.call(car, input)
		return
	var throttle := _scale(throttle_down, input & CarSim.INPUT_ACCELERATE != 0)
	var brake := _scale(brake_down, input & CarSim.INPUT_BRAKE != 0)
	input &= ~(CarSim.INPUT_ACCELERATE | CarSim.INPUT_BRAKE)
	if throttle > 0:
		input |= CarSim.INPUT_ACCELERATE
		if throttle < 256:
			car.set_power((car.power_scale * throttle) >> 8, 1)
	elif brake > 0:
		input |= CarSim.INPUT_BRAKE
		if brake < 256:
			car.set_brakes((car.brake_scale * brake) >> 8, 1)
	original.call(car, input)


## A pedal as a scale out of 256: how far it is down, else the key's 0 or 256.
static func _scale(down: int, key: bool) -> int:
	if down == 0:
		return 256 if key else 0
	return (down * 256 + TOP / 2) / TOP
