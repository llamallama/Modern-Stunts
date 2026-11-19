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
## while the Controls pages' Rumble is off. A boost's first RUMBLE_KICK ms are one harder pulse
## (KICK_WEAK / KICK_STRONG) before the steady ones.
## Boost effects (view only; each view's own, eased in and out by EASE a second of race time, so they
## hold while the race stands): the camera (the frame's live Camera3D, placed again each picture) turned
## by a small shake (SHAKE radians at full) and widened by FOV_WIDEN (its fov, or a cockpit frustum's
## size and offset; the unwidened values taken again whenever something else set them); a radial blur
## (the post-process pass "boost.blur", race scope) towards the view's centre, stronger towards its
## edges (BLUR at full), not in a replay or with the cockpit dashboard up; the bar flashing white when
## the meter fills (FLASH_FADE a second); the rev needle pegged at the gauge's end while the
## dashboard's car boosts (the "dashboard" entry wrapped: BoostDash, the made Dashboard's variables
## copied, with the rpm past the gauge's last point).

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
const RUMBLE_KICK := 220
const KICK_WEAK := 0.8
const KICK_STRONG := 0.9
const EASE := 8.0
const SHAKE := 0.004
const FOV_WIDEN := 0.15
const BLUR := 0.08
const FLASH_FADE := 2.5
const BLUR_PASS := "boost.blur"
const BLUR_SHADER := """
shader_type canvas_item;
uniform sampler2D screen_tex : hint_screen_texture, filter_linear;
uniform vec4 rect0;
uniform float strength0 = 0.0;
uniform vec4 rect1;
uniform float strength1 = 0.0;

bool inside(vec2 uv, vec4 r) {
	return uv.x >= r.x && uv.y >= r.y && uv.x < r.x + r.z && uv.y < r.y + r.w;
}

vec3 blur(vec2 uv, vec4 r, float s) {
	vec2 c = r.xy + r.zw * 0.5;
	float edge = smoothstep(0.3, 1.0, length((uv - c) / (r.zw * 0.5)));
	vec2 stp = (uv - c) * s * edge / 10.0;
	vec3 sum = vec3(0.0);
	for (int i = 0; i < 10; i++) {
		sum += texture(screen_tex, clamp(uv - stp * float(i), r.xy, r.xy + r.zw)).rgb;
	}
	return sum / 10.0;
}

void fragment() {
	vec2 uv = SCREEN_UV;
	vec3 col = texture(screen_tex, uv).rgb;
	if (strength0 > 0.0005 && inside(uv, rect0)) {
		col = blur(uv, rect0, strength0);
	} else if (strength1 > 0.0005 && inside(uv, rect1)) {
		col = blur(uv, rect1, strength1);
	}
	COLOR = vec4(col, 1.0);
}
"""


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


## The dashboard with its rev needle pegged while `pegged` (Callable(CarData) -> bool) says so.
class BoostDash:
	extends Dashboard
	var pegged: Callable

	func update(steering: int, speed: int, rpm: int, knob: Vector2i, changing_gear: bool, gear_timer: int) -> bool:
		if pegged.is_valid() and bool(pegged.call(car)):
			rpm = 0xFFFF
		return super.update(steering, speed, rpm, knob, changing_gear, gear_timer)


## The player's meter, then the second player's.
var states: Array[BoostState] = [BoostState.new(), BoostState.new()]
## Each car's push a tick (sim_reset).
var _pushes := [0, 0]
## Each view's bar (seat 0, 1): [frame, back, fill] ColorRects, [] before it is drawn.
var _bars := [[], []]
## Each seat's last rumble pulse (Time.get_ticks_msec), -1 none; the frame time it saw last.
var _rumbled := [-1, -1]
var _last_time := [-1.0, -1.0]
## Each seat's harder first pulse's end (ms), eased boost (0-1), flash (0-1), meter at the last picture,
## camera state ({camera, base, set}: the unshaken transform and the projection as found and as set),
## and the process frame of its last picture; each race car's CarData (sim_reset).
var _kick_until := [0, 0]
var _boost := [0.0, 0.0]
var _flash := [0.0, 0.0]
var _last_meter := [0, 0]
var _lens := [{}, {}]
var _seen_at := [-10, -10]
var _cars := [null, null]
var _blur: ShaderMaterial


func _plugin_loaded() -> void:
	game.input.add_action(ACTION, {"label": "Boost", "keys": ["Shift"], "pad": ["face_right"]})
	game.input.add_action(P2_ACTION, {"label": "Player 2: boost", "keys": ["M"], "pad": ["face_right"], "mirrors": ACTION})
	if game.settings != null:
		game.settings.forget("plugin." + info.id, "key")  # its key option from before the Controls pages bound it
	for s in states:
		register_sim_state(s)
	wrap_routine("update_car_speed", _speed)
	var shader := Shader.new()
	shader.code = BLUR_SHADER
	_blur = ShaderMaterial.new()
	_blur.shader = shader
	game.views.add_pass(BLUR_PASS, _blur, 0, info.id, ViewRegistry.SCOPE_RACE)
	game.views.replace("dashboard", _make_dashboard, info.id)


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
		_cars[i] = race.cars[i].car if i < race.cars.size() else null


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
	var time := float(frame.get("time", 0.0))
	var dt := clampf(time - float(_last_time[seat]), 0.0, 0.1) if float(_last_time[seat]) >= 0.0 else 0.0
	var moving := time != float(_last_time[seat])
	_last_time[seat] = time
	_boost[seat] = lerpf(float(_boost[seat]), 1.0 if s.boosting else 0.0, minf(1.0, dt * EASE))
	if s.meter > int(_last_meter[seat]):
		_flash[seat] = 1.0
	_last_meter[seat] = s.meter
	_flash[seat] = maxf(0.0, float(_flash[seat]) - dt * FLASH_FADE)
	fill.color = (FILL_ON if s.boosting else FILL).lerp(Color.WHITE, _flash[seat])
	rect.color = BORDER.lerp(Color.WHITE, _flash[seat])
	var replaying := bool(frame.get("replaying", false))
	_camera_effect(seat, frame.get("camera") as Camera3D, time)
	_blur_effect(seat, overlay, 0.0 if replaying or bool(frame.get("dashboard", false)) else BLUR * float(_boost[seat]))
	_rumble(seat, s.boosting and moving and not replaying and not bool(frame.get("demo", false)))


## The view's camera shaken and widened by the seat's eased boost (from its unshaken, unwidened state:
## taken again whenever the game placed or set it since this picture's last change).
func _camera_effect(seat: int, camera: Camera3D, time: float) -> void:
	if camera == null or not is_instance_valid(camera):
		return
	var lens: Dictionary = _lens[seat]
	if lens.get("camera") != camera:
		lens = {"camera": camera}
		_lens[seat] = lens
	var k := float(_boost[seat])
	if not lens.has("xf_set") or not camera.transform.is_equal_approx(lens["xf_set"]):
		lens["xf_base"] = camera.transform
	var base: Transform3D = lens["xf_base"]
	var a := SHAKE * k
	var shake := Basis.from_euler(Vector3((sin(time * 47.0) + 0.5 * sin(time * 29.0)) * a, (sin(time * 53.0 + 1.7) + 0.5 * sin(time * 31.0)) * a, 0.0))
	camera.transform = Transform3D(base.basis * shake, base.origin)
	lens["xf_set"] = camera.transform
	var widen := 1.0 + FOV_WIDEN * k
	if camera.projection == Camera3D.PROJECTION_PERSPECTIVE:
		if not lens.has("fov_set") or not is_equal_approx(camera.fov, float(lens["fov_set"])):
			lens["fov_base"] = camera.fov
		var fov := minf(float(lens["fov_base"]) * widen, 170.0)
		camera.fov = fov
		lens["fov_set"] = camera.fov
	elif camera.projection == Camera3D.PROJECTION_FRUSTUM:
		if not lens.has("size_set") or not is_equal_approx(camera.size, float(lens["size_set"])):
			lens["size_base"] = camera.size
			lens["offset_base"] = camera.frustum_offset
		camera.size = float(lens["size_base"]) * widen
		camera.frustum_offset = (lens["offset_base"] as Vector2) * widen
		lens["size_set"] = camera.size


## The blur pass's strength and place for the seat's view; a view not drawn for a frame gets none.
func _blur_effect(seat: int, overlay: Control, strength: float) -> void:
	if _blur == null:
		return
	var frame_no := Engine.get_process_frames()
	_seen_at[seat] = frame_no
	var viewport := overlay.get_viewport_rect().size
	var r := overlay.get_global_rect()
	_blur.set_shader_parameter("rect%d" % seat, Vector4(r.position.x / viewport.x, r.position.y / viewport.y, r.size.x / viewport.x, r.size.y / viewport.y))
	_blur.set_shader_parameter("strength%d" % seat, strength)
	var other := 1 - seat
	if frame_no - int(_seen_at[other]) > 1:
		_blur.set_shader_parameter("strength%d" % other, 0.0)


## The "dashboard" entry: the game's Dashboard as a BoostDash (its variables copied).
func _make_dashboard(car_dir: String, car_id: String, car: CarData, original: Callable) -> Dashboard:
	var made: Dashboard = original.call(car_dir, car_id, car)
	if made == null or made is BoostDash:
		return made
	var dash := BoostDash.new()
	for p in made.get_property_list():
		if p.usage & PROPERTY_USAGE_SCRIPT_VARIABLE:
			dash.set(p.name, made.get(p.name))
	dash.pegged = _pegged
	return dash


## The race car with these values boosts.
func _pegged(data: CarData) -> bool:
	for i in 2:
		if _cars[i] != null and _cars[i] == data and states[i].boosting:
			return true
	return false


## Seat `seat`'s controllers shake while `on` (pulses refreshed), and stop when it turns off.
func _rumble(seat: int, on: bool) -> void:
	var pads: Controllers = game.controllers if game != null else null
	if pads == null:
		return
	var now := Time.get_ticks_msec()
	if on:
		if int(_rumbled[seat]) < 0:
			for d in _seat_devices(seat):
				pads.rumble(KICK_WEAK, KICK_STRONG, RUMBLE_KICK / 1000.0, d)
			_rumbled[seat] = now
			_kick_until[seat] = now + RUMBLE_KICK
		elif now >= int(_kick_until[seat]) and now - int(_rumbled[seat]) >= RUMBLE_REFRESH:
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
