extends StuntsPlugin
## Analog steering plugin: a stick steers each human's car to its angle via
## upd_statef20_from_steer_input; options dead_zone, dead_zone2 (0-50 %).

const STEER_VALUE := "analog_steering.steer"
const STEER2_VALUE := "analog_steering.steer2"
const STEER_BITS := 8
const DEAD_ZONE := "dead_zone"
const DEAD_ZONE2 := "dead_zone2"


func _plugin_loaded() -> void:
	wrap_routine("upd_statef20_from_steer_input", _analog_steer)
	game.input.add_tick_value(STEER_VALUE, STEER_BITS, info.id)
	game.input.add_tick_value(STEER2_VALUE, STEER_BITS, info.id)


## Each player's dead zone on their Controls page (Menus.controls' "player").
func _menus_ready(menus: Menus) -> void:
	for player in [1, 2]:
		var option := DEAD_ZONE if player == 1 else DEAD_ZONE2
		menus.add_control({"id": "analog_steering." + option, "player": player,
			"label": func() -> String: return "Stick dead zone: %d%%" % dead_zone(option),
			"run": func(_menu: ControlsMenu, _config: Dictionary) -> Variant:
				set_option(option, (dead_zone(option) + 5) % 55)
				return null})


func dead_zone(option := DEAD_ZONE) -> int:
	return clampi(int(get_option(option)), 0, 50)


## Recorded 8-bit tick values: 0 no stick, else 128 + its place (-127..127).
func _input_frame(input: InputRouter, _delta: float) -> void:
	var pads: Controllers = game.controllers
	if pads == null or pads.capturing:
		input.set_tick_value(STEER_VALUE, 0)
		input.set_tick_value(STEER2_VALUE, 0)
		return
	input.set_tick_value(STEER_VALUE, _stick_value(pads, "race_right", DEAD_ZONE))
	var copy := _copy_of(input, "race_right")
	input.set_tick_value(STEER2_VALUE, _stick_value(pads, copy, DEAD_ZONE2) if copy != "" else 0)


func _stick_value(pads: Controllers, action: String, option: String) -> int:
	var stick: Array = pads.stick(action, dead_zone(option) / 100.0)
	return 128 + roundi(float(stick[1]) * 127.0) if stick[0] else 0


## Another player's copy of `action` (add_action's "mirrors"), "" for none.
static func _copy_of(input: InputRouter, action: String) -> String:
	for a: String in input.order:
		if str(input.actions[a].get("mirrors", "")) == action:
			return a
	return ""


## Steps the wheel to the target as a held key does (SteerTable, x4 across the
## centre, same clamps); no stick leaves the tick to the original.
func _analog_steer(car: CarSim, steer: int, original: Callable) -> void:
	if car.is_opponent and not car.human:
		original.call(car, steer)
		return
	var value := STEER2_VALUE if car.is_opponent else STEER_VALUE
	var raw := game.input.tick_value(value, STEER_BITS, car.state.plugin_bits) if game != null and game.input != null else 0
	if raw == 0 or raw == 128:
		original.call(car, steer)
		return
	var target := (raw - 128) * 0xF0 / 127
	var di := car.steering_angle
	if di == target:
		return
	var ten := car.state.fps == 10
	var table: Array[int] = SteerTable.TABLE_10 if ten else SteerTable.TABLE
	var si: int = table[((car.speed2 >> 10) & 0xFC) + (1 if target > di else 2)]
	if (si > 0 and di < -1) or (si < 0 and di > 1):
		si <<= 2
	si = clampi(si, -0xA0, 0xA0) if ten else clampi(si, -0x50, 0x50)
	di = mini(di + si, target) if si > 0 else maxi(di + si, target)
	car.steering_angle = clampi(di, -0xF0, 0xF0)
