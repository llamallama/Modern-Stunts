extends StuntsPlugin
## The boost plugin (res://plugins/boost/, off until switched on: plugin.cfg's default_on; not in the
## original): stunts fill a meter, the boost action spends it. No flags or env vars; its option is in
## user://settings.cfg's [plugin.boost]: strength (a race option: the push as a percentage of the car's
## own first-gear push, 10-100, 25). The boost action's keys (Shift by default: Space is Shift up) and
## buttons are bound on the controller plugin's Controls pages, as every action's.
## A sim plugin (its races enter no high score table, its replays need it), the player's car only.
## Meter (BoostState, kept by the state copies; 0 to METER_MAX, empty at each sim_reset), filled at
## sim_tick_end in units of 1/20 s (2 a tick at 10 fps), nothing while the car is crashed:
##   loop or corkscrew  FLIP_FILL once the car leaves a loop (0x40, 0x41) or corkscrew (0x55, 0x56,
##                      0x75-0x7C; the anchor tile through TrackMap._element_at) on which it went upside
##                      down (the body's up below level: the cosines of pitch and roll of opposite sign)
##   big air            AIR_FILL per unit off the ground (on_ground false) at a touchdown after
##                      BIG_AIR units or more
##   clean landing      CLEAN_FILL CLEAN units after such a touchdown with no crash in between
## Boost: update_car_speed wrapped; while the action's bit is set in state.plugin_bits (game.input:
## its keys, Circle (the right face button) through the controller plugin's pad binding "face_right"), the meter is not empty,
## the car runs, is not in reverse and has a rear wheel on the ground, the speed the original left is
## kept from falling (the rev limiter's and the air's cut; not under the brake) and raised by the push
## (1st gear's ratio and the torque curve's peak through the original's force formula, times strength
## / 100, twice at 10 fps) up to 0xF500, so it goes past top speed; the rpm follows, held at max_rpm;
## the meter drains DRAIN a unit (METER_MAX / DRAIN = 60 units: 3 s from full, in any number of spurts).
## Picture (race_frame): a bar at the window's bottom right on overlay(ORDER), its fill the meter,
## brighter while boosting; the border height / 864 thick.

const ACTION := "boost.use"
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


var state := BoostState.new()
## The race's push a tick (sim_reset).
var _push := 0
var _frame_rect: ColorRect
var _back: ColorRect
var _fill: ColorRect


func _plugin_loaded() -> void:
	game.input.add_action(ACTION, {"label": "Boost", "keys": ["Shift"], "pad": ["face_right"]})
	if game.settings != null:
		game.settings.forget("plugin." + info.id, "key")  # its key option from before the Controls pages bound it
	register_sim_state(state)
	wrap_routine("update_car_speed", _speed)


func _plugin_unloading() -> void:
	if is_instance_valid(_frame_rect):
		_frame_rect.queue_free()


func _sim_reset(race: Race) -> void:
	state.meter = 0
	state.boosting = false
	state.air = 0
	state.landed = -1
	state.flip_tile = -1
	state.inverted = false
	_push = _car_push(race.cars[0].car)


func _sim_tick_end(race: Race) -> void:
	var car := race.cars[0]
	var s := state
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
			_fill_meter(s.air * AIR_FILL)
			s.landed = 0
		s.air = 0
	if s.landed >= 0:
		s.landed += unit
		if s.landed >= CLEAN:
			_fill_meter(CLEAN_FILL)
			s.landed = -1
	var tile := _flip_tile(race, car)
	if tile != s.flip_tile:
		if s.flip_tile >= 0 and s.inverted:
			_fill_meter(FLIP_FILL)
		s.flip_tile = tile
		s.inverted = false
	if tile >= 0 and _upside_down(car):
		s.inverted = true


## update_car_speed with the boost after the original's.
func _speed(car: CarSim, input: int, original: Callable) -> void:
	var before := car.speed
	original.call(car, input)
	if car.is_opponent:
		return
	var s := state
	s.boosting = false
	if s.meter <= 0 or car.crash_state != 0 or car.current_gear == 0 or not _held(car):
		return
	if car.surface_whl[2] + car.surface_whl[3] == 0:
		return
	var unit := 2 if car.state.fps == 10 else 1
	var base := car.speed
	if (input & 3) != CarSim.INPUT_BRAKE:
		base = maxi(base, before)
	var boosted := mini(base + _push * unit, 0xF500)
	car.speed = boosted
	car.speed2 = boosted
	if not car.changing_gear:
		car.currpm = mini((boosted * car.gear_ratio) >> 16, car.car.max_rpm)
	s.meter = maxi(0, s.meter - DRAIN * unit)
	s.boosting = true


func _held(car: CarSim) -> bool:
	if game == null or game.input == null:
		return false
	var bit: int = game.input.plugin_bit(ACTION)
	return bit >= 0 and (car.state.plugin_bits >> bit) & 1 != 0


func _fill_meter(amount: int) -> void:
	state.meter = mini(METER_MAX, state.meter + amount)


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
	var found: Array = map._element_at(col, row)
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
	var overlay: Control = (frame["overlay"] as Callable).call(ORDER)
	if not is_instance_valid(_frame_rect) or _frame_rect.get_parent() != overlay:
		_frame_rect = ColorRect.new()
		_frame_rect.mouse_filter = Control.MOUSE_FILTER_IGNORE
		_frame_rect.color = BORDER
		_back = ColorRect.new()
		_back.mouse_filter = Control.MOUSE_FILTER_IGNORE
		_back.color = BACK
		_fill = ColorRect.new()
		_fill.mouse_filter = Control.MOUSE_FILTER_IGNORE
		_frame_rect.add_child(_back)
		_back.add_child(_fill)
		overlay.add_child(_frame_rect)
	var h := overlay.size.y
	var line := maxf(1.0, roundf(h / 864.0))
	var bar := Vector2(roundf(h * 0.22), roundf(h * 0.03))
	var margin := roundf(h * 0.025)
	_frame_rect.position = overlay.size - bar - Vector2(margin, margin)
	_frame_rect.size = bar
	_back.position = Vector2(line, line)
	_back.size = bar - Vector2(line, line) * 2.0
	_fill.size = Vector2(roundf(_back.size.x * state.meter / METER_MAX), _back.size.y)
	_fill.color = FILL_ON if state.boosting else FILL
