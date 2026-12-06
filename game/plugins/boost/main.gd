extends StuntsPlugin
## Sim plugin: every loop, corkscrew, pipe and big air fills a human's meter.
## Holding boost spends the meter to push the car past top speed.

const ACTION := "boost.use"
const P2_ACTION := "boost.p2_use"
## Meter units are 1/20 s of race (2 a tick at 10 fps).
## Boost drains DRAIN meter a unit, so a second of boost is SECOND meter.
const DRAIN := 10
const SECOND := 200
## Each Stunt reward level's payout %.
const REWARDS := {"Low": 50, "Normal": 100, "High": 150, "Huge": 200}
## Payouts at 100 %.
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
const FLIP_KINDS := ["loop", "lco0", "rco0", "pipe", "pip2", "spip", "hpip", "vcor"]
const NO_PIECE := Vector2i(-1, -1)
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
const SHAKE := 0.004
const FOV_WIDEN := 0.15
const BLUR := 0.08
const FLASH_FADE := 2.5
## Design choices for the meter bar: its size and distance from the corner as
## shares of the overlay's height, and the height that gives a 1 pixel border.
const BAR_SIZE := Vector2(0.22, 0.03)
const BAR_MARGIN := 0.025
const BORDER_PER_HEIGHT := 864.0
## Design choices for the shake: each axis is two sines at these rates (rad/s).
const SHAKE_PITCH_RATES := Vector2(47.0, 29.0)
const SHAKE_YAW_RATES := Vector2(53.0, 31.0)
## Design choices: the yaw sine's phase, and the second sine's share of each.
const SHAKE_YAW_PHASE := 1.7
const SHAKE_SECOND_SHARE := 0.5
## Design choice: the eased boost's change a second (1/4 s from off to full).
const EASE := 4.0
## A full-screen quad in a view's 3D world: overlays draw after it, unblurred.
const BLUR_SHADER := """
shader_type spatial;
render_mode unshaded, fog_disabled, cull_disabled, depth_test_disabled, depth_draw_never, shadows_disabled;
uniform sampler2D screen_tex : hint_screen_texture, filter_linear;
uniform float strength = 0.0;
uniform vec2 centre = vec2(0.5);

void vertex() {
	POSITION = vec4(VERTEX.xy, CLIP_SPACE_FAR, 1.0);
}

void fragment() {
	vec2 uv = SCREEN_UV;
	float edge = smoothstep(0.3, 1.0, length((uv - centre) * 2.0));
	vec2 stp = (uv - centre) * strength * edge / 10.0;
	vec3 sum = vec3(0.0);
	for (int i = 0; i < 10; i++) {
		sum += texture(screen_tex, uv - stp * float(i)).rgb;
	}
	ALBEDO = sum / 10.0;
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
	## The centre of the flip piece under the car, or NO_PIECE. Whether it
	## flipped there, and the units left until that flip pays, or 0.
	var flip_piece := NO_PIECE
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
	## The full meter and the payout % (sim_reset, from the options).
	var full := 3 * SECOND
	var payout := 100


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
## Each seat's bar: [frame, back, fill] ColorRects, [] before it is drawn.
var _bars := [[], []]
## Per seat: last rumble pulse (ticks msec, -1 none); frame time last seen.
var _rumbled := [-1, -1]
var _last_time := [-1.0, -1.0]
## Per seat: kick end (ms), eased boost, flash, last meter, and the CarData
## of the car that last boosted.
var _kick_until := [0, 0]
var _boost := [0.0, 0.0]
var _flash := [0.0, 0.0]
var _last_meter := [0, 0]
var _cars := [null, null]
## Per seat: the frame root that its bar and blur are drawn in.
var _roots := [0, 0]
## Per seat: the blur's quad, null before it is made.
var _quads: Array[MeshInstance3D] = [null, null]
var _blur_shader: Shader


func _plugin_loaded() -> void:
	var added := input.add_action(ACTION, {"label": "Boost", "keys": ["Shift"], "pad": ["face_bottom"], "read_in": ["race"]})
	added = input.add_action(P2_ACTION, {"label": "Player 2: boost", "keys": ["M"], "pad": ["face_bottom"], "mirrors": ACTION}) and added
	if not added:
		fail("a boost action name is taken or the plugin bits are used up")
		return
	for s in states:
		race.add_state(s)
	race.wrap_routine("update_car_speed", _speed)
	_blur_shader = Shader.new()
	_blur_shader.code = BLUR_SHADER
	views.set_dashboard_base(_make_dashboard)


func _sim_reset(_sim: SimApi) -> void:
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
		s.full = int(settings.value("seconds")) * SECOND
		s.payout = int(REWARDS.get(str(settings.value("reward")), 100))


func _sim_tick_end(sim: SimApi) -> void:
	for i in states.size():
		var car := sim.car_state(i)
		if car != null and (i == 0 or car.human):
			_car_tick(sim, car, states[i])


func _car_tick(sim: SimApi, car: SimCar, s: BoostState) -> void:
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
	var unit := _unit(sim.fps())
	_jump_tick(s, car, unit)
	var piece := _flip_piece(sim, car)
	if piece != s.flip_piece:
		if s.flip_piece != NO_PIECE and s.inverted:
			s.flip_due = CLEAN
		s.flip_piece = piece
		s.inverted = false
	if piece != NO_PIECE and _upside_down(car):
		s.inverted = true
	if s.flip_due > 0:
		s.flip_due -= unit
		if s.flip_due <= 0:
			s.flip_due = 0
			_fill(s, FLIP_FILL)


## Hops are one jump until the car has CLEAN units on the ground. The jump
## pays once if one hop was big air that climbed RISE above its take-off.
static func _jump_tick(s: BoostState, car: SimCar, unit: int) -> void:
	var y := floori(car.body.y) >> 6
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
				_fill(s, s.jump_air * AIR_FILL / 4 + CLEAN_FILL)
			s.big = false
			s.jump_air = 0
			s.settled = -1


## A crash, a respawn or a new race loses a jump or flip not paid yet.
static func _drop_pending(s: BoostState) -> void:
	s.air = 0
	s.jump_air = 0
	s.big = false
	s.settled = -1
	s.flip_piece = NO_PIECE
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
func _speed(sim: SimApi, car: CarSim, keys: int, original: Callable) -> void:
	var before := car.speed
	original.call(car, keys)
	if car.is_opponent and not car.human:
		return
	var seat := car.number
	var s := states[seat]
	s.boosting = false
	if s.meter <= 0 or car.crash_state != 0 or car.current_gear == 0 or not sim.held(P2_ACTION if seat == 1 else ACTION):
		return
	if car.surface_whl[2] + car.surface_whl[3] == 0:
		return
	var unit := _unit(sim.fps())
	var base := car.speed
	if (keys & 3) != CarSim.INPUT_BRAKE:
		base = maxi(base, before)
	var boosted := mini(base + _car_push(car.car) * unit, 0xF500)
	car.speed = boosted
	car.speed2 = boosted
	if not car.changing_gear:
		car.currpm = mini((boosted * car.gear_ratio) >> 16, car.car.max_rpm)
	s.meter = maxi(0, s.meter - DRAIN * unit)
	_cars[seat] = car.car
	s.boosting = true


static func _fill(s: BoostState, amount: int) -> void:
	var before := s.meter
	s.meter = mini(s.full, s.meter + amount * s.payout / 100)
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
	return maxi(1, d * int(settings.value("strength")) / 100)


## Meter units (1/20 s) in one tick: 2 at 10 fps, else 1.
static func _unit(fps: int) -> int:
	return 2 if fps == 10 else 1


## The centre of the FLIP_KINDS piece under the body, else NO_PIECE.
static func _flip_piece(sim: SimApi, car: SimCar) -> Vector2i:
	var body := car.body
	var element := sim.element_at(Vector3i(floori(body.x) >> 6, floori(body.y) >> 6, floori(body.z) >> 6))
	if not str(element.get("kind", "")) in FLIP_KINDS:
		return NO_PIECE
	return element["centre"]


## Up points below level: cos(pitch), cos(roll) of opposite sign (1/1024 turn).
static func _upside_down(car: SimCar) -> bool:
	return _cos_negative(car.rot_x) != _cos_negative(car.rot_z)


static func _cos_negative(angle: int) -> bool:
	var a := angle & 0x3FF
	return a > 256 and a < 768


func _race_frame(frame: Dictionary) -> void:
	_draw(0, frame)


func _seat_frame(frame: Dictionary) -> void:
	_draw(1, frame)


func _draw(seat: int, frame: Dictionary) -> void:
	var root_id := (frame["root"] as Node).get_instance_id()
	if _roots[seat] != root_id:
		_roots[seat] = root_id
		_bars[seat] = []
		_quads[seat] = null
	var bar: Array = _bars[seat]
	if bar.is_empty() or not is_instance_valid(bar[0]):
		bar = _new_bar(frame)
		if bar.is_empty():
			return
		_bars[seat] = bar
	if not is_instance_valid(_quads[seat]):
		_quads[seat] = _new_quad(frame)
	var overlay: Control = (bar[0] as Node).get_parent()
	var rect: ColorRect = bar[0]
	var back: ColorRect = bar[1]
	var fill: ColorRect = bar[2]
	var s := states[seat]
	var h := overlay.size.y
	var line := maxf(1.0, roundf(h / BORDER_PER_HEIGHT))
	var size := (BAR_SIZE * h).round()
	var margin := roundf(h * BAR_MARGIN)
	rect.position = overlay.size - size - Vector2(margin, margin)
	rect.size = size
	back.position = Vector2(line, line)
	back.size = size - Vector2(line, line) * 2.0
	fill.size = Vector2(roundf(back.size.x * s.meter / s.full), back.size.y)
	var time := float(frame.get("time", 0.0))
	var dt := clampf(time - float(_last_time[seat]), 0.0, 0.1) if float(_last_time[seat]) >= 0.0 else 0.0
	var moving := time != float(_last_time[seat])
	_last_time[seat] = time
	_boost[seat] = move_toward(float(_boost[seat]), 1.0 if s.boosting else 0.0, dt * EASE)
	if s.meter > int(_last_meter[seat]):
		_flash[seat] = 1.0
	_last_meter[seat] = s.meter
	_flash[seat] = maxf(0.0, float(_flash[seat]) - dt * FLASH_FADE)
	fill.color = (FILL_ON if s.boosting else FILL).lerp(Color.WHITE, _flash[seat])
	rect.color = BORDER.lerp(Color.WHITE, _flash[seat])
	var replaying := bool(frame.get("replaying", false))
	_blur_effect(seat, frame, 0.0 if replaying else BLUR * float(_boost[seat]))
	_rumble(seat, s.boosting and moving and not replaying and not bool(frame.get("demo", false)))


## The meter bar as [frame, back, fill] ColorRects over `frame`'s view; [] when
## the view refuses it.
func _new_bar(frame: Dictionary) -> Array:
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
	if not views.add_overlay(frame, rect, ORDER):
		rect.free()
		return []
	return [rect, back, fill]


## The camera_offset filter: shakes and widens the view by the eased boost.
func _camera_offset(offset: Dictionary, seat: int, frame: Dictionary) -> Dictionary:
	var k := float(_boost[seat])
	var time := float(frame["time"])
	var a := SHAKE * k
	var pitch := (sin(time * SHAKE_PITCH_RATES.x) + SHAKE_SECOND_SHARE * sin(time * SHAKE_PITCH_RATES.y)) * a
	var yaw := (sin(time * SHAKE_YAW_RATES.x + SHAKE_YAW_PHASE) + SHAKE_SECOND_SHARE * sin(time * SHAKE_YAW_RATES.y)) * a
	var out := offset.duplicate()
	out["turn"] = Vector3(pitch, yaw, 0.0)
	out["widen"] = 1.0 + FOV_WIDEN * k
	return out


## The seat's blur around the point straight ahead of its camera; hidden at 0.
func _blur_effect(seat: int, frame: Dictionary, strength: float) -> void:
	var quad := _quads[seat]
	if not is_instance_valid(quad):
		return
	var camera: Camera3D = frame.get("camera")
	quad.visible = camera != null and strength > 0.0
	if not quad.visible:
		return
	var ahead := camera.unproject_position(camera.global_position - camera.global_basis.z)
	var material := quad.material_override as ShaderMaterial
	material.set_shader_parameter("centre", ahead / camera.get_viewport().get_visible_rect().size)
	material.set_shader_parameter("strength", strength)


## The blur shows first in mid-race, so the race draws it once as it loads.
func _race_scene(scene: Dictionary) -> void:
	var sample := _quad()
	if not views.warm_up(scene, sample):
		sample.free()


## The blur's quad in `frame`'s 3D world, never culled; null when the view
## refuses it.
func _new_quad(frame: Dictionary) -> MeshInstance3D:
	var quad := _quad()
	quad.visible = false
	if not views.add_node(frame, quad):
		quad.free()
		return null
	RenderingServer.instance_set_ignore_culling(quad.get_instance(), true)
	return quad


func _quad() -> MeshInstance3D:
	var mesh := QuadMesh.new()
	mesh.size = Vector2(2.0, 2.0)
	var material := ShaderMaterial.new()
	material.shader = _blur_shader
	# First of the transparent objects, as the screen copy holds none of them.
	material.render_priority = Material.RENDER_PRIORITY_MIN
	var quad := MeshInstance3D.new()
	quad.mesh = mesh
	quad.material_override = material
	quad.cast_shadow = GeometryInstance3D.SHADOW_CASTING_SETTING_OFF
	return quad


## A new BoostDash for the game's dashboard entry to fill.
func _make_dashboard() -> Dashboard:
	var dash := BoostDash.new()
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
	var now := Time.get_ticks_msec()
	if on:
		if int(_rumbled[seat]) < 0:
			for d in input.controllers(seat):
				input.rumble(d, KICK_WEAK, KICK_STRONG, RUMBLE_KICK / 1000.0)
			_rumbled[seat] = now
			_kick_until[seat] = now + RUMBLE_KICK
		elif now >= int(_kick_until[seat]) and now - int(_rumbled[seat]) >= RUMBLE_REFRESH:
			for d in input.controllers(seat):
				input.rumble(d, RUMBLE_WEAK, RUMBLE_STRONG, RUMBLE_SECONDS)
			_rumbled[seat] = now
	elif int(_rumbled[seat]) >= 0:
		for d in input.controllers(seat):
			input.stop_rumble(d)
		_rumbled[seat] = -1
