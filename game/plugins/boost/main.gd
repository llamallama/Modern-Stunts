extends StuntsPlugin
## The boost plugin (res://plugins/boost/, off until switched on: plugin.cfg's default_on; not in the
## original): stunts fill a meter, the boost action spends it. No flags or env vars; its option is in
## user://settings.cfg's [plugin.boost]: strength (a race option: the push as a percentage of the car's
## own first-gear push, 10-100, 25). The boost action's keys (Shift by default: Space is Shift up) and
## buttons are bound on the Options menu's Controls pages, as every action's.
## A sim plugin (its races enter no high score table, its replays need it), the player's car and a
## second player's (CarSim.human, a split screen), each with its own meter and action: the second
## player's P2_ACTION (M by default; "mirrors" the boost action, so it is set on the Controls pages'
## Player 2 controls), never the computer's car.
## Meter (BoostState, one per car, kept by the state copies; 0 to METER_MAX, empty at each sim_reset), filled at
## sim_tick_end in units of 1/20 s (2 a tick at 10 fps), nothing while the car is crashed:
##   loop or corkscrew  FLIP_FILL once the car leaves a loop (0x40, 0x41) or corkscrew (0x55, 0x56,
##                      0x75-0x7C; the anchor tile through TrackMap.element_at) on which it went upside
##                      down (the body's up below level: the cosines of pitch and roll of opposite sign)
##   big air            AIR_FILL per unit off the ground (on_ground false) at a touchdown after
##                      BIG_AIR units or more
##   clean landing      CLEAN_FILL CLEAN units after such a touchdown with no crash in between
## Boost: update_car_speed wrapped; while the action's bit is set in state.plugin_bits (game.input:
## its keys, Circle (the right face button) through the game controllers' pad binding "face_right"), the meter is not empty,
## the car runs, is not in reverse and has a rear wheel on the ground, the speed the original left is
## kept from falling (the rev limiter's and the air's cut; not under the brake) and raised by the push
## (1st gear's ratio and the torque curve's peak through the original's force formula, times strength
## / 100, twice at 10 fps) up to 0xF500, so it goes past top speed; the rpm follows, held at max_rpm;
## the meter drains DRAIN a unit (METER_MAX / DRAIN = 60 units: 3 s from full, in any number of spurts).
## Picture (race_frame; seat_frame for a split screen's second view): a bar at the view's bottom right
## on overlay(ORDER), its fill the view's player's meter, brighter while boosting; the border height /
## 864 thick.
## Rumble (view only, the same pictures): while the view's player boosts and the race moves (the
## frame's time going on; not in a replay or the demo), that player's controllers (Game.controllers,
## the second player's those whose race_accelerate is routed away) shake at RUMBLE_WEAK / RUMBLE_STRONG
## in RUMBLE_SECONDS pulses started again every RUMBLE_REFRESH ms, so it dies out on its own when the
## pictures stop; stopped when the boost ends, the race stands or the plugin is switched off; nothing
## while the Controls pages' Rumble is off.

const ACTION := "boost.use"
const P2_ACTION := "boost.p2_use"
const METER_MAX := 600
const DRAIN := 10
const FLIP_FILL := 200
const AIR_FILL := 5
const BIG_AIR := 15
const CLEAN := 10
const CLEAN_FILL := 100
const FLIP_ELEMENTS := [0x40, 0x41, 0x55, 0x56, 0x75, 0x76, 0x77, 0x78, 0x79, 0x7A, 0x7B, 0x7C]
const ORDER := 10
const BORDER := Color(0.85, 0.85, 0.85)
const BACK := Color(0.0, 0.0, 0.0, 0.7)
const FILL := Color(1.0, 0.62, 0.1)
const FILL_ON := Color(1.0, 0.92, 0.45)
const RUMBLE_WEAK := 0.35
const RUMBLE_STRONG := 0.15
const RUMBLE_SECONDS := 0.15
const RUMBLE_REFRESH := 80


class BoostState:
	extends RefCounted
	var meter := 0
	var boosting := false
	## Units off the ground so far.
	var air := 0
	## Units since a big air's touchdown, -1 none.
	var landed := -1
	## The loop or corkscrew the car is on (its anchor's key, -1 none), and whether it went upside down there.
	var flip_tile := -1
	var inverted := false


## The player's meter, then the second player's.
var states: Array[BoostState] = [BoostState.new(), BoostState.new()]
## Each car's push a tick (sim_reset).
var _pushes := [0, 0]
## Each view's bar (seat 0, 1): [frame, back, fill] ColorRects, [] before it is drawn.
var _bars := [[], []]
## Each seat's last rumble pulse (Time.get_ticks_msec), -1 none; the frame time it saw last.
var _rumbled := [-1, -1]
var _last_time := [-1.0, -1.0]


func _plugin_loaded() -> void:
	game.input.add_action(ACTION, {"label": "Boost", "keys": ["Shift"], "pad": ["face_right"]})
	game.input.add_action(P2_ACTION, {"label": "Player 2: boost", "keys": ["M"], "pad": ["face_right"], "mirrors": ACTION})
	if game.settings != null:
		game.settings.forget("plugin." + info.id, "key")  # its key option from before the Controls pages bound it
	for s in states:
		register_sim_state(s)
	wrap_routine("update_car_speed", _speed)


func _plugin_unloading() -> void:
	for seat in 2:
		_rumble(seat, false)
	for bar: Array in _bars:
		if not bar.is_empty() and is_instance_valid(bar[0]):
			(bar[0] as Node).queue_free()


func _sim_reset(race: Race) -> void:
	for i in states.size():
		var s := states[i]
		s.meter = 0
		s.boosting = false
		s.air = 0
		s.landed = -1
		s.flip_tile = -1
		s.inverted = false
		_pushes[i] = _car_push(race.cars[i].car) if i < race.cars.size() else 0


## The meters of the player's car and a second player's.
func _sim_tick_end(race: Race) -> void:
	for i in race.cars.size():
		if i == 0 or race.cars[i].human:
			_car_tick(race, race.cars[i], states[i])


func _car_tick(race: Race, car: CarSim, s: BoostState) -> void:
	if car.crash_state != 0:
		s.air = 0
		s.landed = -1
		s.flip_tile = -1
		return
	var unit := 2 if car.state.fps == 10 else 1
	if not car.on_ground:
		s.air += unit
	else:
		if s.air >= BIG_AIR:
			_fill_meter(s, s.air * AIR_FILL)
			s.landed = 0
		s.air = 0
	if s.landed >= 0:
		s.landed += unit
		if s.landed >= CLEAN:
			_fill_meter(s, CLEAN_FILL)
			s.landed = -1
	var tile := _flip_tile(race, car)
	if tile != s.flip_tile:
		if s.flip_tile >= 0 and s.inverted:
			_fill_meter(s, FLIP_FILL)
		s.flip_tile = tile
		s.inverted = false
	if tile >= 0 and _upside_down(car):
		s.inverted = true


## update_car_speed with the boost after the original's (the computer's car none).
func _speed(car: CarSim, input: int, original: Callable) -> void:
	var before := car.speed
	original.call(car, input)
	if car.is_opponent and not car.human:
		return
	var seat := 1 if car.is_opponent else 0
	var s := states[seat]
	s.boosting = false
	if s.meter <= 0 or car.crash_state != 0 or car.current_gear == 0 or not _held(car, P2_ACTION if seat == 1 else ACTION):
		return
	if car.surface_whl[2] + car.surface_whl[3] == 0:
		return
	var unit := 2 if car.state.fps == 10 else 1
	var base := car.speed
	if (input & 3) != CarSim.INPUT_BRAKE:
		base = maxi(base, before)
	var boosted := mini(base + int(_pushes[seat]) * unit, 0xF500)
	car.speed = boosted
	car.speed2 = boosted
	if not car.changing_gear:
		car.currpm = mini((boosted * car.gear_ratio) >> 16, car.car.max_rpm)
	s.meter = maxi(0, s.meter - DRAIN * unit)
	s.boosting = true


func _held(car: CarSim, action: String) -> bool:
	if game == null or game.input == null:
		return false
	var bit: int = game.input.plugin_bit(action)
	return bit >= 0 and (car.state.plugin_bits >> bit) & 1 != 0


static func _fill_meter(s: BoostState, amount: int) -> void:
	s.meter = mini(METER_MAX, s.meter + amount)


## The original's force formula (update_car_speed) for 1st gear at the torque curve's peak, times strength.
func _car_push(data: CarData) -> int:
	if data == null or data.gear_ratios.size() < 2 or data.mass == 0:
		return 0
	var peak := 0
	for t in data.torque_curve:
		peak = maxi(peak, t)
	var d := (((data.gear_ratios[1] >> 8) * peak) & 0xFFFF) >> 4
	d = (((d * 0x19) & 0xFFFFFFFF) / data.mass) >> 1
	return maxi(1, d * int(get_option("strength")) / 100)


## The key of the loop or corkscrew under the car's body (its anchor tile), -1 for anything else.
func _flip_tile(race: Race, car: CarSim) -> int:
	var map := race.map
	if map == null:
		return -1
	var col := (floori(car.wheels.body.x) >> 6) / TrackMap.TILE
	var row := (floori(car.wheels.body.z) >> 6) / TrackMap.TILE
	if col < 0 or row < 0 or col >= TrackMap.SIZE or row >= TrackMap.SIZE:
		return -1
	var found: Array = map.element_at(col, row)
	if not int(found[0]) in FLIP_ELEMENTS:
		return -1
	var centre: Vector2 = found[1]
	return int(centre.y) * 0x10000 + int(centre.x)


## The body's up points below level: cos(pitch) and cos(roll) of opposite sign (1/1024 turns).
static func _upside_down(car: CarSim) -> bool:
	return _cos_negative(car.wheels.rot_x) != _cos_negative(car.wheels.rot_z)


static func _cos_negative(angle: int) -> bool:
	var a := angle & 0x3FF
	return a > 256 and a < 768


func _race_frame(frame: Dictionary) -> void:
	_draw(0, frame)


## A split screen's second view: the second player's meter.
func _seat_frame(frame: Dictionary) -> void:
	_draw(1, frame)


func _draw(seat: int, frame: Dictionary) -> void:
	var overlay: Control = (frame["overlay"] as Callable).call(ORDER)
	var bar: Array = _bars[seat]
	if bar.is_empty() or not is_instance_valid(bar[0]) or (bar[0] as Node).get_parent() != overlay:
		var rect := ColorRect.new()
		rect.mouse_filter = Control.MOUSE_FILTER_IGNORE
		rect.color = BORDER
		var back := ColorRect.new()
		back.mouse_filter = Control.MOUSE_FILTER_IGNORE
		back.color = BACK
		var fill := ColorRect.new()
		fill.mouse_filter = Control.MOUSE_FILTER_IGNORE
		rect.add_child(back)
		back.add_child(fill)
		overlay.add_child(rect)
		bar = [rect, back, fill]
		_bars[seat] = bar
	var rect: ColorRect = bar[0]
	var back: ColorRect = bar[1]
	var fill: ColorRect = bar[2]
	var s := states[seat]
	var h := overlay.size.y
	var line := maxf(1.0, roundf(h / 864.0))
	var size := Vector2(roundf(h * 0.22), roundf(h * 0.03))
	var margin := roundf(h * 0.025)
	rect.position = overlay.size - size - Vector2(margin, margin)
	rect.size = size
	back.position = Vector2(line, line)
	back.size = size - Vector2(line, line) * 2.0
	fill.size = Vector2(roundf(back.size.x * s.meter / METER_MAX), back.size.y)
	fill.color = FILL_ON if s.boosting else FILL
	var time := float(frame.get("time", 0.0))
	var moving := time != float(_last_time[seat])
	_last_time[seat] = time
	_rumble(seat, s.boosting and moving and not bool(frame.get("replaying", false)) and not bool(frame.get("demo", false)))


## Seat `seat`'s controllers shake while `on` (pulses refreshed), and stop when it turns off.
func _rumble(seat: int, on: bool) -> void:
	var pads: Controllers = game.controllers if game != null else null
	if pads == null:
		return
	var now := Time.get_ticks_msec()
	if on:
		if int(_rumbled[seat]) < 0 or now - int(_rumbled[seat]) >= RUMBLE_REFRESH:
			for d in _seat_devices(seat):
				pads.rumble(RUMBLE_WEAK, RUMBLE_STRONG, RUMBLE_SECONDS, d)
			_rumbled[seat] = now
	elif int(_rumbled[seat]) >= 0:
		for d in _seat_devices(seat):
			pads.stop_rumble(d)
		_rumbled[seat] = -1


## The connected controllers giving seat `seat`'s actions: the second player's those routed away.
func _seat_devices(seat: int) -> Array[int]:
	var out: Array[int] = []
	for d in Input.get_connected_joypads():
		var second: bool = game.input.routed_action("joy%d" % d, "race_accelerate") != "race_accelerate"
		if second == (seat == 1):
			out.append(d)
	return out
