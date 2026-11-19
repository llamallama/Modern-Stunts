extends StuntsPlugin
## The analog steering plugin (res://plugins/analog_steering/, off until switched on: plugin.cfg's
## default_on; not in the original): a controller's stick steers the player's car towards its angle,
## and a second player's controller's (a split screen's) the second player's car (CarSim.human).
## No flags or env vars; its options are in user://settings.cfg's [plugin.analog_steering]: dead_zone
## and dead_zone2 (the player's and a second player's, 0 to 50 % of the stick's travel, 15; also each
## on their player's Controls page).
## A sim plugin (its races enter no high score table, its replays need it), so it switches only
## outside a race; it wraps upd_statef20_from_steer_input. Each frame (input_frame) the stick bound to
## Steer right (Controllers.stick: its "<axis>+" binding; "-" turns it round) of the controller moved
## furthest gives the tick value "analog_steering.steer" (InputRouter.add_tick_value, 8 bits,
## recorded): 0 no stick (none connected, bound or seen at rest; a scripted launch has no
## controllers), else 128 + the stick's place out of its dead zone, -127 to 127, which makes the
## target angle place * 240 / 127 (truncated). The wheel moves towards the target as the original
## moves it while the key that way is held (the speed's step from SteerTable, four times across the
## centre, the original's clamps) and stops on it; the stick in its dead zone leaves the tick to the
## original (the keys, the wheel's return). A stick out of its dead zone goes before the keys.
## A second player's: the stick bound to the action that is the second player's copy of Steer right
## (add_action's "mirrors": the split screen plugin's), of the controllers that give it (the player's
## route it away), out of dead_zone2, as the tick value "analog_steering.steer2"; none without such
## an action.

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


## This frame's tick value (the header's).
func _input_frame(input: InputRouter, _delta: float) -> void:
	var pads: Controllers = game.controllers
	if pads == null or pads.capturing:
		input.set_tick_value(STEER_VALUE, 0)
		input.set_tick_value(STEER2_VALUE, 0)
		return
	input.set_tick_value(STEER_VALUE, _stick_value(pads, "race_right", DEAD_ZONE))
	var copy := _copy_of(input, "race_right")
	input.set_tick_value(STEER2_VALUE, _stick_value(pads, copy, DEAD_ZONE2) if copy != "" else 0)


## The tick value of the stick bound to `action`, out of dead zone option `option`: 0 none, else 128
## + its place, -127 to 127.
func _stick_value(pads: Controllers, action: String, option: String) -> int:
	var stick: Array = pads.stick(action, dead_zone(option) / 100.0)
	return 128 + roundi(float(stick[1]) * 127.0) if stick[0] else 0


## The action that is another player's copy of `action` (add_action's "mirrors"), "" for none.
static func _copy_of(input: InputRouter, action: String) -> String:
	for a: String in input.order:
		if str(input.actions[a].get("mirrors", "")) == action:
			return a
	return ""


## upd_statef20_from_steer_input wrapped (the player's car and a second player's, each tick): the
## tick's stick (its recorded tick value) as the header says, else the original.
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
