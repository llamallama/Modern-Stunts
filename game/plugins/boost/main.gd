extends StuntsPlugin
## Sim plugin: every loop, corkscrew, pipe and big air fills a human's meter.
## Holding boost spends the meter to push the car past top speed.

const ACTION := "boost.use"
const P2_ACTION := "boost.p2_use"
## Meter units are 1/20 s of race (2 a tick at 10 fps).
const METER_MAX := 600
const DRAIN := 10
const RECT_PARAMS := [&"rect0", &"rect1"]
const STRENGTH_PARAMS := [&"strength0", &"strength1"]
const FLIP_FILL := 150
## Meter for every 4 units in the air.
const AIR_FILL := 15
const BIG_AIR := 15
## Units on the ground, uncrashed, before a jump or flip pays.
const CLEAN := 10
const CLEAN_FILL := 75
## World units a hop must climb above its take-off to be a jump, not a fall.
const RISE := 16
## Flip pieces: loops, corkscrews, pipes and half pipes.
const FLIP_ELEMENTS := [0x40, 0x41, 0x44, 0x45, 0x46, 0x47, 0x48, 0x49, 0x53, 0x54, 0x55, 0x56,
	0x75, 0x76, 0x77, 0x78, 0x79, 0x7A, 0x7B, 0x7C, 0xD2, 0xD3]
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
	## This hop's units in the air, its take-off and highest body height.
	var air := 0
	var takeoff_y := 0
	var peak_y := 0
	## The jump's air over all its hops, whether a hop was big air, and its
	## units on the ground since the last touchdown. -1 means no jump.
	var jump_air := 0
	var big := false
	var settled := -1
	## The anchor key of the flip piece under the car, or -1. Whether it
	## flipped there, and the units left until that flip pays, or 0.
	var flip_tile := -1
	var inverted := false
	var flip_due := 0
	## Path progress: a step count that rises at each new piece or lap, and
	## the step at which the car last entered each Vector2i(lap, piece).
	var step := 0
	var at := Vector2i(-1, -2)
	var entered := {}
	## Each fill as Vector2i(step, amount), for a respawn to take back.
	var fills: Array[Vector2i] = []
	## The car's last respawn tick seen.
	var respawned := -1


## A Dashboard whose rev needle pegs while `pegged.call(car)` is true.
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
## Each seat's bar: [frame, back, fill] ColorRects, [] before it is drawn.
var _bars := [[], []]
## Per seat: last rumble pulse (ticks msec, -1 none); frame time last seen.
var _rumbled := [-1, -1]
var _last_time := [-1.0, -1.0]
## Per seat: kick end (ms), eased boost, flash, last meter, camera state, last
## picture's process frame; each car's CarData (sim_reset).
var _kick_until := [0, 0]
var _boost := [0.0, 0.0]
var _flash := [0.0, 0.0]
var _last_meter := [0, 0]
var _lens := [{}, {}]
var _seen_at := [-10, -10]
## What the blur material holds now, per seat; null before the first send.
var _sent_rect := [null, null]
var _sent_strength := [null, null]
var _cars := [null, null]
var _blur: ShaderMaterial


func _plugin_loaded() -> void:
	var added: bool = game.input.add_action(ACTION, {"label": "Boost", "keys": ["Shift"], "pad": ["face_bottom"]})
	added = game.input.add_action(P2_ACTION, {"label": "Player 2: boost", "keys": ["M"], "pad": ["face_bottom"], "mirrors": ACTION}) and added
	if not added:
		fail("a boost action name is taken or the plugin bits are used up")
		return
	if game.settings != null:
		game.settings.forget("plugin." + info.id, "key")  # its key option from before the Controls pages bound it
	for s in states:
		register_sim_state(s)
	wrap_routine("update_car_speed", _speed)
	var shader := Shader.new()
	shader.code = BLUR_SHADER
	_blur = ShaderMaterial.new()
	_sent_rect = [null, null]
	_sent_strength = [null, null]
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
		_drop_pending(s)
		s.step = 0
		s.at = Vector2i(-1, -2)
		s.entered = {}
		s.fills = []
		s.respawned = -1
		_pushes[i] = _car_push(race.cars[i].car) if i < race.cars.size() else 0
		_cars[i] = race.cars[i].car if i < race.cars.size() else null


func _sim_tick_end(race: Race) -> void:
	for i in race.cars.size():
		if i == 0 or race.cars[i].human:
			_car_tick(race, race.cars[i], states[i])


func _car_tick(race: Race, car: CarSim, s: BoostState) -> void:
	var place := Vector2i(car.lap(), car.path_piece())
	if car.respawn_tick != s.respawned:
		s.respawned = car.respawn_tick
		_take_back(s, place)
		_drop_pending(s)
		return
	if place != s.at:
		s.at = place
		s.step += 1
		s.entered[place] = s.step
	if car.crash_state != 0:
		_drop_pending(s)
		return
	var unit := _unit(car)
	_jump_tick(s, car, unit)
	var tile := _flip_anchor(race, car)
	if tile != s.flip_tile:
		if s.flip_tile >= 0 and s.inverted:
			s.flip_due = CLEAN
		s.flip_tile = tile
		s.inverted = false
	if tile >= 0 and _upside_down(car):
		s.inverted = true
	if s.flip_due > 0:
		s.flip_due -= unit
		if s.flip_due <= 0:
			s.flip_due = 0
			_fill(s, car, FLIP_FILL)


## Hops are one jump until the car has CLEAN units on the ground. The jump
## pays once if one hop was big air that climbed RISE above its take-off.
static func _jump_tick(s: BoostState, car: CarSim, unit: int) -> void:
	var y := floori(car.wheels.body.y) >> 6
	if not car.on_ground:
		if s.air == 0:
			s.takeoff_y = y
			s.peak_y = y
		s.air += unit
		s.jump_air += unit
		s.peak_y = maxi(s.peak_y, y)
	elif s.air > 0:
		if s.air >= BIG_AIR and s.peak_y - s.takeoff_y >= RISE:
			s.big = true
		s.air = 0
		s.settled = 0
	elif s.settled >= 0:
		s.settled += unit
		if s.settled >= CLEAN:
			if s.big:
				_fill(s, car, s.jump_air * AIR_FILL / 4 + CLEAN_FILL)
			s.big = false
			s.jump_air = 0
			s.settled = -1


## A crash, a respawn or a new race loses a jump or flip not paid yet.
static func _drop_pending(s: BoostState) -> void:
	s.air = 0
	s.jump_air = 0
	s.big = false
	s.settled = -1
	s.flip_tile = -1
	s.inverted = false
	s.flip_due = 0


## A respawn to `place` takes back the fills made after the car last entered
## it, by driving order, so a fork's piece numbers don't matter.
static func _take_back(s: BoostState, place: Vector2i) -> void:
	var since := int(s.entered.get(place, -1))
	if since < 0:
		return
	var kept: Array[Vector2i] = []
	var lost := 0
	for f in s.fills:
		if f.x > since:
			lost += f.y
		else:
			kept.append(f)
	s.fills = kept
	s.meter = maxi(0, s.meter - lost)
	for key: Vector2i in s.entered.keys():
		if int(s.entered[key]) > since:
			s.entered.erase(key)
	s.at = place


## After the original: boost keeps the speed from falling (not when braking) and
## adds the push, to 0xF500; not in reverse, a rear wheel down, meter left.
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
	var unit := _unit(car)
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


static func _fill(s: BoostState, car: CarSim, amount: int) -> void:
	var before := s.meter
	s.meter = mini(METER_MAX, s.meter + amount)
	if s.meter > before:
		s.fills.append(Vector2i(s.step, s.meter - before))


## update_car_speed's force formula for 1st gear at peak torque, x strength %.
func _car_push(data: CarData) -> int:
	if data == null or data.gear_ratios.size() < 2 or data.mass == 0:
		return 0
	var peak := 0
	for t in data.torque_curve:
		peak = maxi(peak, t)
	var d := (((data.gear_ratios[1] >> 8) * peak) & 0xFFFF) >> 4
	d = (((d * 0x19) & 0xFFFFFFFF) / data.mass) >> 1
	return maxi(1, d * int(get_option("strength")) / 100)


## Meter units (1/20 s) in one tick: 2 at 10 fps, else 1.
static func _unit(car: CarSim) -> int:
	return 2 if car.state.fps == 10 else 1


## Anchor-tile key of the FLIP_ELEMENTS piece under the body, else -1.
func _flip_anchor(race: Race, car: CarSim) -> int:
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


## Up points below level: cos(pitch), cos(roll) of opposite sign (1/1024 turn).
static func _upside_down(car: CarSim) -> bool:
	return _cos_negative(car.wheels.rot_x) != _cos_negative(car.wheels.rot_z)


static func _cos_negative(angle: int) -> bool:
	var a := angle & 0x3FF
	return a > 256 and a < 768


func _race_frame(frame: Dictionary) -> void:
	_draw(0, frame)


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


## Shakes and widens the camera by the eased boost from its own state, taken
## again whenever the game moved or set it since this changed it.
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


## The seat's blur; the other seat's drops to 0 once its view goes undrawn.
func _blur_effect(seat: int, overlay: Control, strength: float) -> void:
	if _blur == null:
		return
	var frame_no := Engine.get_process_frames()
	_seen_at[seat] = frame_no
	var viewport := overlay.get_viewport_rect().size
	var r := overlay.get_global_rect()
	var rect := Vector4(r.position.x / viewport.x, r.position.y / viewport.y, r.size.x / viewport.x, r.size.y / viewport.y)
	if rect != _sent_rect[seat]:
		_blur.set_shader_parameter(RECT_PARAMS[seat], rect)
		_sent_rect[seat] = rect
	_send_strength(seat, strength)
	var other := 1 - seat
	if frame_no - int(_seen_at[other]) > 1:
		_send_strength(other, 0.0)


func _send_strength(seat: int, strength: float) -> void:
	if strength != _sent_strength[seat]:
		_blur.set_shader_parameter(STRENGTH_PARAMS[seat], strength)
		_sent_strength[seat] = strength


## The "dashboard" entry: the game's Dashboard copied into a BoostDash.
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


## Short pulses refreshed while `on`, so rumble dies out if pictures stop; the
## first is a harder kick.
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


## Seat 1's controllers are those whose race_accelerate is routed away.
func _seat_devices(seat: int) -> Array[int]:
	return _seat_of(Input.get_connected_joypads(), seat, game.input)


static func _seat_of(devices: Array[int], seat: int, router: InputRouter) -> Array[int]:
	var out: Array[int] = []
	for d in devices:
		var second: bool = router.routed_action("joy%d" % d, "race_accelerate") != "race_accelerate"
		if second == (seat == 1):
			out.append(d)
	return out
