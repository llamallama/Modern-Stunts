class_name Controllers
extends RefCounted
## Game controllers (not in the original) feed the named actions as keys do;
## data in res://input/controllers.json, plugin API in docs/plugins/input.md.

const BUTTONS := {
	"a": JOY_BUTTON_A, "b": JOY_BUTTON_B, "x": JOY_BUTTON_X, "y": JOY_BUTTON_Y, "back": JOY_BUTTON_BACK,
	"guide": JOY_BUTTON_GUIDE, "start": JOY_BUTTON_START, "leftstick": JOY_BUTTON_LEFT_STICK,
	"rightstick": JOY_BUTTON_RIGHT_STICK, "leftshoulder": JOY_BUTTON_LEFT_SHOULDER,
	"rightshoulder": JOY_BUTTON_RIGHT_SHOULDER, "dpup": JOY_BUTTON_DPAD_UP, "dpdown": JOY_BUTTON_DPAD_DOWN,
	"dpleft": JOY_BUTTON_DPAD_LEFT, "dpright": JOY_BUTTON_DPAD_RIGHT, "misc1": JOY_BUTTON_MISC1,
	"paddle1": JOY_BUTTON_PADDLE1, "paddle2": JOY_BUTTON_PADDLE2, "paddle3": JOY_BUTTON_PADDLE3,
	"paddle4": JOY_BUTTON_PADDLE4, "touchpad": JOY_BUTTON_TOUCHPAD,
}
const AXES := {
	"leftx": JOY_AXIS_LEFT_X, "lefty": JOY_AXIS_LEFT_Y, "rightx": JOY_AXIS_RIGHT_X, "righty": JOY_AXIS_RIGHT_Y,
	"lefttrigger": JOY_AXIS_TRIGGER_LEFT, "righttrigger": JOY_AXIS_TRIGGER_RIGHT,
}
## InputRouter.PAD_BUTTONS (add_action's pad) -> binding names.
const PAD := {
	"face_bottom": "a", "face_right": "b", "face_left": "x", "face_top": "y", "shoulder_left": "leftshoulder",
	"shoulder_right": "rightshoulder", "trigger_left": "lefttrigger", "trigger_right": "righttrigger",
	"stick_left": "leftstick", "stick_right": "rightstick", "dpad_up": "dpup", "dpad_down": "dpdown",
	"dpad_left": "dpleft", "dpad_right": "dpright", "start": "start", "select": "back", "guide": "guide",
	"left_stick_up": "lefty-", "left_stick_down": "lefty+", "left_stick_left": "leftx-",
	"left_stick_right": "leftx+", "right_stick_up": "righty-", "right_stick_down": "righty+",
	"right_stick_left": "rightx-", "right_stick_right": "rightx+",
}
const BINDING_NAMES := ["a", "b", "x", "y", "back", "guide", "start", "leftstick", "rightstick",
	"leftshoulder", "rightshoulder", "dpup", "dpdown", "dpleft", "dpright", "misc1", "paddle1", "paddle2",
	"paddle3", "paddle4", "touchpad", "leftx-", "leftx+", "lefty-", "lefty+", "rightx-", "rightx+",
	"righty-", "righty+", "lefttrigger", "righttrigger"]

const DATA := "res://input/controllers.json"
## The player's car each tick: [weak, strong] pulses of CAR_PULSE seconds,
## past the next tick, so each lasts as long as its cause.
const CAR_PULSE := 0.1
const WALL_RUMBLE := Vector2(0.6, 0.2)
## A hard landing, for LANDING_TICKS: strong from LANDING_STRONG.x just past
## the sound's fall (0xFA) to .y at the crash's (0x5AEB).
const LANDING_WEAK := 0.1
const LANDING_STRONG := Vector2(0.3, 0.9)
const LANDING_TICKS := 2
## Sliding tyres by the surface under them (TrackMap: road, dirt, ice, grass);
## ice is nearly still, as it gives no grip to feel.
const SKID_RUMBLE := {1: Vector2(0.25, 0.0), 2: Vector2(0.4, 0.25), 3: Vector2(0.05, 0.0),
	4: Vector2(0.08, 0.2)}
## Dirt and grass at speed, sliding or not; full at ROUGH_MPH.
const ROUGH_RUMBLE := {2: Vector2(0.05, 0.05), 4: Vector2(0.05, 0.05)}
const ROUGH_MPH := 60.0
## A drive's end by end_kind: crash, water, finish, as [weak, strong, seconds].
const END_RUMBLE := {1: [0.5, 1.0, 0.6], 2: [0.8, 0.3, 0.8], 3: [0.25, 0.0, 0.3]}
const END_KINDS := {1: "crash", 2: "water", 3: "finish"}
## The race's own rumbles by kind, as the Controls page names them.
const RUMBLE_KINDS := {"wall": "Walls", "landing": "Hard landings", "skid": "Skids",
	"ground": "Dirt and grass", "crash": "Crashes", "water": "Water", "finish": "Finish"}
## The colours SDL and Linux give players 1 to 7 on connecting; Godot cannot
## read a controller's own colour back, so these stand in for it.
const DEFAULT_LIGHTS: Array[Color] = [Color(0, 0, 0.25), Color(0.25, 0, 0), Color(0, 0.25, 0),
	Color(0.125, 0, 0.125), Color(0.125, 0.0625, 0), Color(0, 0.0625, 0.0625),
	Color(0.0625, 0.0625, 0.0625)]

var game: Game
var input: InputRouter
var settings: GameSettings
## {} when controllers.json cannot be read: no controller is fed.
var data := {}
var threshold := 0.5
## Action -> bindings chosen on the Controls pages, over the controllers' own.
var user_bindings := {}
var rumble_on := true
## RUMBLE_KINDS switched off on the Controls page: kind -> true.
var rumble_off := {}
var lights_on := true
## [car id, paint] while a car menu shows the player's car, else []; the
## lights show it.
var picking := []
## [car id, paint] while a car menu shows the opponent's car, else [].
var picking_opponent := []
var last_device := -1
## Nothing is fed while the Controls pages wait for a button.
var capturing := false
## Device -> {entry, bindings, by_binding, state, timer, armed}; an axis counts
## once armed (seen near rest): an unmapped axis resting at -1 holds nothing.
var _devices := {}
var _repeat := {}
## Rebuilt when the router's actions change (plugins add theirs).
var _action_count := -1
## Not in a replay or the demo; _end_kind is Game.race_end_kind last seen.
var _driving := false
var _end_kind := 0
## The race's game_frame last felt, and the state car_rumble keeps for the
## player's car between ticks.
var _car_frame := -1
var _car_state := new_car_rumble_state()
## Device -> {car, off, owner, frame, end, state}: plugins' car rumbles, each
## kept as the player's car's is.
var _car_rumbles := {}
## Device -> Color shown; _car_lights: "<id>/<paint>/<files version>" -> Color.
var _lights := {}
## Device -> [[colour, owner], ...]: plugins' colours, the last one shown.
var _light_overrides := {}
## Device -> [[on, owner], ...]: plugins' rumble switches, the last one used.
var _rumble_switches := {}
var _car_lights := {}
var _quit := false
## Player 1's motor that only switches on and off (--rumble-fd); null without.
var motor: PulseMotor


func _init(owner: Game, router: InputRouter, game_settings: GameSettings) -> void:
	game = owner
	input = router
	settings = game_settings
	migrate(settings)
	var d: Variant = JSON.parse_string(FileAccess.get_file_as_string(DATA)) if FileAccess.file_exists(DATA) else null
	if not (d is Dictionary) or not ((d as Dictionary).get("controllers") is Array):
		push_error("[controllers] %s is missing or not readable" % DATA)
		return
	data = d
	threshold = float(data.get("threshold", 0.5))
	for action in data.get("repeat", []):
		_repeat[str(action)] = true
	user_bindings = settings.controller_bindings() if settings != null else {}
	rumble_on = settings.controller_flag("rumble", true) if settings != null else true
	var off: Variant = settings.controller_value("rumble_off", []) if settings != null else []
	for kind in (off if off is Array else []):
		rumble_off[str(kind)] = true
	lights_on = settings.controller_flag("lights", true) if settings != null else true
	Input.joy_connection_changed.connect(_on_joy_changed)
	for device in Input.get_connected_joypads():
		_connect(device)


## Takes over the old controller plugin's [plugin.controller] settings once.
static func migrate(game_settings: GameSettings) -> void:
	if game_settings == null:
		return
	for key in ["bindings", "rumble"]:
		if game_settings.has_value("plugin.controller", key) and not game_settings.has_value("controllers", key):
			game_settings.set_controller_value(key, game_settings.plugin_option("controller", key))
	for key in ["bindings", "rumble"]:
		game_settings.forget("plugin.controller", key)
	game_settings.forget("plugins", "controller")


func quit() -> void:
	if Input.joy_connection_changed.is_connected(_on_joy_changed):
		Input.joy_connection_changed.disconnect(_on_joy_changed)
	stop_rumble()
	if motor != null:
		motor.close()
	_quit = true
	for device: int in _devices:
		_show_light(device, default_light(device))


func race_event(hook: String) -> void:
	match hook:
		"race_start", "race_restart", "race_resume":
			_driving = true
			_end_kind = game.race_end_kind()
			var race: Race = game.current_race()
			_car_state["landed_seen"] = race.cars[0].landed_tick if race != null else -1
			for feel: Dictionary in _car_rumbles.values():
				_settle_car_rumble(feel, race)
		"replay_start":
			_driving = false
		"race_end":
			_watch_end()
			_watch_plugin_cars()
			_driving = false


func frame(delta: float) -> void:
	_watch_end()
	_watch_car()
	_watch_plugin_cars()
	_update_lights()
	if input.revision != _action_count:
		_rebuild()
	if capturing:
		return
	var rate := float(data.get("repeat_rate", 0.08))
	for device: int in _devices:
		var dev: Dictionary = _devices[device]
		var state: Dictionary = dev["state"]
		var timer: Dictionary = dev["timer"]
		for binding: String in dev["by_binding"]:
			var bound: PackedStringArray = dev["by_binding"][binding]
			var on := binding_on(device, binding)
			if on and not state.get(binding, false):
				last_device = device
				input.last_press_from_controller = true
				input.press_first(bound, "joy%d" % device)
				timer[binding] = float(data.get("repeat_delay", 0.4))
			elif on and input.menus_on:
				var repeats := PackedStringArray(Array(bound).filter(func(a: String) -> bool: return _repeat.has(a)))
				if not repeats.is_empty():
					timer[binding] = float(timer.get(binding, 0.0)) - delta
					if timer[binding] <= 0.0:
						timer[binding] += rate
						input.press_first(repeats, "joy%d" % device)
			state[binding] = on
		var source := "joy%d" % device
		for action: String in dev["bindings"]:
			var held := false
			for binding: String in dev["bindings"][action]:
				if state.get(binding, false):
					held = true
					break
			input.set_held(action, source, held)


## Each connected controller's type, without its name's bracketed part.
func device_names() -> PackedStringArray:
	var names := PackedStringArray()
	for device: int in _devices:
		names.append(str(_devices[device]["entry"].get("name", "Controller")).get_slice(" (", 0))
	return names


## [found, -1 to 1]: the bound stick or trigger furthest past `dead_zone`
## among controllers not routed to another player.
func stick(action: String, dead_zone: float) -> Array:
	var found := false
	var best := 0.0
	for device: int in _devices:
		if input.routed_action("joy%d" % device, action) != action:
			continue  # another player's controller (InputRouter.route_source)
		var dev: Dictionary = _devices[device]
		for binding: String in dev["bindings"].get(action, []):
			var axis := binding.trim_suffix("+").trim_suffix("-")
			if not AXES.has(axis):
				continue
			var a := Input.get_joy_axis(device, AXES[axis]) * (-1.0 if binding.ends_with("-") else 1.0)
			if absf(a) <= threshold:
				dev["armed"][axis] = true
			if not dev["armed"].has(axis):
				continue
			found = true
			var out := 0.0 if absf(a) <= dead_zone else signf(a) * minf((absf(a) - dead_zone) / maxf(1.0 - dead_zone, 0.01), 1.0)
			if absf(out) > absf(best):
				best = out
	return [found, best]


func _watch_end() -> void:
	if not _driving or game == null:
		return
	var kind: int = game.race_end_kind()
	if kind == _end_kind:
		return
	_end_kind = kind
	if not END_RUMBLE.has(kind) or rumble_off.has(END_KINDS[kind]):
		return
	var r: Array = END_RUMBLE[kind]
	for d in player_devices():
		rumble(r[0], r[1], r[2], d)


func _watch_car() -> void:
	var race: Race = game.current_race() if _driving and game != null else null
	if race == null or race.state.replaying or race.state.game_frame == _car_frame:
		return
	_car_frame = race.state.game_frame
	var r := _car_rumble(race.cars[0])
	if r != Vector2.ZERO:
		for d in player_devices():
			rumble(r.x, r.y, CAR_PULSE, d)


## Each plugin car rumble's car as _watch_car and _watch_end feel the
## player's, while a player drives that car.
func _watch_plugin_cars() -> void:
	var race: Race = game.current_race() if _driving and game != null else null
	if race == null or race.state.replaying:
		return
	for device: int in _car_rumbles:
		var feel: Dictionary = _car_rumbles[device]
		var index: int = feel["car"]
		if index >= race.cars.size() or (index != 0 and not race.cars[index].human):
			continue
		var car: CarSim = race.cars[index]
		if race.state.game_frame != feel["frame"]:
			feel["frame"] = race.state.game_frame
			var r := car_rumble(car, feel["off"], feel["state"])
			if r != Vector2.ZERO:
				rumble(r.x, r.y, CAR_PULSE, device)
		if car.crash_state == feel["end"]:
			continue
		feel["end"] = car.crash_state
		if END_RUMBLE.has(car.crash_state) and not END_KINDS[car.crash_state] in feel["off"]:
			var e: Array = END_RUMBLE[car.crash_state]
			rumble(e[0], e[1], e[2], device)


## `device` rumbles for race car `car` (0 or 1) as player 1's do for car 0,
## less the RUMBLE_KINDS in `off`; car -1 withdraws `owner`'s.
func set_car_rumble(device: int, car: int, off: Array, owner := "") -> void:
	owner = PluginHost.owner_or(owner)
	var had: Dictionary = _car_rumbles.get(device, {})
	if car < 0:
		if had.get("owner", "") == owner:
			_car_rumbles.erase(device)
		return
	if not had.is_empty() and had["owner"] == owner and had["car"] == car:
		had["off"] = off.duplicate()
		return
	var feel := {"car": car, "off": off.duplicate(), "owner": owner}
	_settle_car_rumble(feel, game.current_race() if game != null else null)
	_car_rumbles[device] = feel


## The plugin that rumbles `device` for a car, "" for none.
func car_rumble_owner(device: int) -> String:
	return str(_car_rumbles.get(device, {}).get("owner", ""))


## `feel` starts from its car as it is now, so nothing past is felt.
func _settle_car_rumble(feel: Dictionary, race: Race) -> void:
	var car: CarSim = race.cars[feel["car"]] if race != null and feel["car"] < race.cars.size() else null
	feel["frame"] = -1
	feel["end"] = car.crash_state if car != null else 0
	feel["state"] = new_car_rumble_state()
	feel["state"]["landed_seen"] = car.landed_tick if car != null else -1


## The player's car_rumble.
func _car_rumble(car: CarSim) -> Vector2:
	return car_rumble(car, rumble_off.keys(), _car_state)


## The state car_rumble keeps for one car between ticks: the landed_tick last
## felt, so no landing is missed, and a landing's strong motor and ticks left.
static func new_car_rumble_state() -> Dictionary:
	return {"landed_seen": -1, "thump": Vector2.ZERO}


## This tick's [weak, strong] for `car`, the strongest of each motor, without
## the RUMBLE_KINDS in `off`; `state` is its new_car_rumble_state.
static func car_rumble(car: CarSim, off: Array, state: Dictionary) -> Vector2:
	var landed: bool = car.landed_tick >= 0 and car.landed_tick != state["landed_seen"]
	state["landed_seen"] = car.landed_tick
	if car.crash_state != 0:
		state["thump"] = Vector2.ZERO
		return Vector2.ZERO
	var r := Vector2.ZERO
	if car.skid & 0x10 != 0 and not "wall" in off:
		r = r.max(WALL_RUMBLE)
	if landed and not "landing" in off:
		var t := clampf(inverse_lerp(0xFA, 0x5AEB, car.landed_fall), 0.0, 1.0)
		state["thump"] = Vector2(lerpf(LANDING_STRONG.x, LANDING_STRONG.y, t), LANDING_TICKS)
	var thump: Vector2 = state["thump"]
	if thump.y > 0:
		r = r.max(Vector2(LANDING_WEAK, thump.x))
		thump.y -= 1
		state["thump"] = thump
	var rough := minf(absf(car.mph()) / ROUGH_MPH, 1.0)
	for surface: int in car.surface_whl:
		if car.skid & 6 != 0 and SKID_RUMBLE.has(surface) and not "skid" in off:
			r = r.max(SKID_RUMBLE[surface])
		if ROUGH_RUMBLE.has(surface) and not "ground" in off:
			r = r.max(ROUGH_RUMBLE[surface] * rough)
	return r


## Player 1's controllers, the one used last alone if it is one; never one
## routed to another player's actions (InputRouter.route_source).
func player_devices() -> Array:
	var own := seat_devices(0)
	return [last_device] if own.has(last_device) else own


## The connected controllers of seat 0 (player 1) or seat 1: seat 1's are those
## whose race_accelerate is routed to another action (InputRouter.route_source).
func seat_devices(seat: int) -> Array[int]:
	var out: Array[int] = []
	for d: int in _devices.keys():
		var own := input.routed_action("joy%d" % d, "race_accelerate") == "race_accelerate"
		if own == (seat == 0):
			out.append(d)
	return out


func _save(key: String, value: Variant) -> void:
	if settings != null:
		settings.set_controller_value(key, value)


## `device` -1: the one used last; weak is the high-frequency motor, strong
## the low, 0 to 1, as on a PS4. The controllers it reached, rumble on or off.
func rumble(weak: float, strong: float, seconds: float, device := -1) -> Array:
	weak = clampf(weak, 0.0, 1.0)
	strong = clampf(strong, 0.0, 1.0)
	var targets := _targets(device)
	for d in targets:
		if not rumble_on_for(d):
			continue
		var feel: Dictionary = _devices[d]["entry"].get("rumble", {})
		var s := maxf(strong, weak * float(feel.get("blend", 0.0)))
		Input.start_joy_vibration(d, _shaped(weak, feel.get("weak", [])), _shaped(s, feel.get("strong", [])), seconds)
	if motor != null and _player_one(targets).any(rumble_on_for):
		motor.rumble(weak, strong, seconds)
	return targets


## The devices of `targets` that are player 1's, whose rumble the motor shares.
func _player_one(targets: Array) -> Array:
	var own := seat_devices(0)
	return targets.filter(func(d: int) -> bool: return own.has(d))


## One motor through a controller's [dead zone, curve, gain] (controllers.json).
static func _shaped(v: float, motor: Array) -> float:
	if motor.size() != 3:
		return v
	if v <= float(motor[0]):
		return 0.0
	return clampf(float(motor[2]) * pow(v, float(motor[1])), 0.0, 1.0)


## The controllers it reached.
func stop_rumble(device := -1) -> Array:
	var targets := _targets(device)
	for d in targets:
		Input.stop_joy_vibration(d)
	if motor != null and not _player_one(targets).is_empty():
		motor.stop()
	return targets


func set_lights(on: bool) -> void:
	lights_on = on
	_save("lights", on)
	_lights.clear()


## A light shows a plugin's colour in a race and on the car menus, else its
## player's car in a race and the car being picked; elsewhere the default.
func _update_lights() -> void:
	if _quit:
		return
	var menus: Menus = game.plugins.menus if game != null and game.plugins != null else null
	var racing := lights_on and menus != null and game.in_race()
	var picked := lights_on and menus != null and not racing and picking.size() == 2
	var on_car_menu := picked or (lights_on and menus != null and not racing and picking_opponent.size() == 2)
	var own := Color.WHITE
	if picked:
		own = car_light(str(picking[0]), int(picking[1]))
	elif racing:
		own = car_light(str(menus.config["car"]), int(menus.config["paint"]))
	for device: int in _devices:
		var colour := default_light(device)
		if (racing or on_car_menu) and _light_overrides.has(device):
			colour = (_light_overrides[device] as Array).back()[0]
		elif racing or picked:
			colour = own
		_show_light(device, colour)


func default_light(device: int) -> Color:
	return DEFAULT_LIGHTS[device % DEFAULT_LIGHTS.size()]


func _show_light(device: int, colour: Color) -> void:
	if _lights.get(device) != colour and Input.has_joy_light(device):
		Input.set_joy_light(device, colour)
	_lights[device] = colour


## `colour` null withdraws `owner`'s colour.
func set_light(device: int, colour: Variant, owner := "") -> void:
	owner = PluginHost.owner_or(owner)
	var list: Array = (_light_overrides.get(device, []) as Array).filter(func(e: Array) -> bool: return e[1] != owner)
	if colour is Color:
		list.append([colour, owner])
	if list.is_empty():
		_light_overrides.erase(device)
	else:
		_light_overrides[device] = list


## From PluginHost._unload.
func remove_owner(owner: String) -> void:
	for device: int in _light_overrides.keys():
		set_light(device, null, owner)
	for device: int in _rumble_switches.keys():
		set_device_rumble(device, null, owner)
	for device: int in _car_rumbles.keys():
		set_car_rumble(device, -1, [], owner)


## car0's light colour; white for a car that cannot be read, or before the
## menus.
func car_light(id: String, paint: int) -> Color:
	var menus: Menus = game.plugins.menus if game != null and game.plugins != null else null
	if menus == null:
		return Color.WHITE
	var key := "%s/%d/%d" % [id, paint, GameFiles.version]  # a plugin's game files change cars
	if not _car_lights.has(key):
		var dir := StuntsData.car_dir(menus.screen.data_dir, id)
		var shape := StuntsData.load_car_chunk(dir, id, "car0")
		_car_lights[key] = shape_light(shape, paint, menus.screen.palette)
	return _car_lights[key]


## The paint job's colour on the most face area, a face counting once per other
## colour it takes in other jobs; linear, as the LED is, at full brightness.
static func shape_light(shape: StuntsShape, paint: int, palette: PackedColorArray) -> Color:
	if shape == null or shape.num_paints == 0 or palette.size() < 256:
		return Color.WHITE
	var areas := {}
	for prim: Dictionary in shape.prims:
		var idx: PackedInt32Array = prim["indices"]
		var type := int(prim["type"])
		if not StuntsShape.is_polygon(type) or idx.size() < 3:
			continue  # particles, lines, spheres and wheels have no face to weigh
		var materials: PackedByteArray = prim["materials"]
		var others := -1
		var seen := {}
		for m in materials:
			if not seen.has(m):
				seen[m] = true
				others += 1
		if others == 0:
			continue  # trim, the same in every paint job
		var material := int(materials[paint % shape.num_paints])
		if ShapeMesh.is_see_through(material):
			continue
		var area := 0.0
		for k in range(1, idx.size() - 1):
			area += (shape.verts[idx[k]] - shape.verts[idx[0]]).cross(shape.verts[idx[k + 1]] - shape.verts[idx[0]]).length() / 2.0
		var index: int = MaterialColors.PALETTE_INDEX[material] if material < MaterialColors.PALETTE_INDEX.size() else material
		areas[index & 0xFF] = float(areas.get(index & 0xFF, 0.0)) + area * others
	var best := Color.WHITE
	var most := 0.0
	for index: int in areas:
		if areas[index] > most:
			most = areas[index]
			best = palette[index]
	var c := best.srgb_to_linear()
	var top := maxf(c.r, maxf(c.g, c.b))
	return Color(c.r / top, c.g / top, c.b / top) if top > 0.0 else Color.WHITE


func set_rumble(on: bool) -> void:
	rumble_on = on
	_save("rumble", on)
	if not on:
		for d: int in _devices:
			if not _rumble_switches.has(d):
				stop_rumble(d)


func set_rumble_kind(kind: String, on: bool) -> void:
	if on:
		rumble_off.erase(kind)
	else:
		rumble_off[kind] = true
	_save("rumble_off", rumble_off.keys())


## Whether `device` rumbles: a plugin's switch for it, else the Controls
## page's Rumble.
func rumble_on_for(device: int) -> bool:
	if _rumble_switches.has(device):
		return bool((_rumble_switches[device] as Array).back()[0])
	return rumble_on


## A switch of `owner`'s for one controller's rumble, over the Controls page's
## Rumble; `on` null withdraws it. Switching off stops what plays.
func set_device_rumble(device: int, on: Variant, owner := "") -> void:
	owner = PluginHost.owner_or(owner)
	var was := rumble_on_for(device)
	var list: Array = (_rumble_switches.get(device, []) as Array).filter(func(e: Array) -> bool: return e[1] != owner)
	if on is bool:
		list.append([on, owner])
	if list.is_empty():
		_rumble_switches.erase(device)
	else:
		_rumble_switches[device] = list
	if was and not rumble_on_for(device):
		stop_rumble(device)


func devices() -> Array:
	return _devices.keys()


func entry_of(device: int) -> Dictionary:
	return _devices[device]["entry"] if _devices.has(device) else {}


## The entry's names, then common_names.
func binding_label(binding: String, entry: Dictionary) -> String:
	var names: Dictionary = entry.get("names", {})
	var common: Dictionary = data.get("common_names", {})
	return str(names.get(binding, common.get(binding, binding)))


## The Controls pages' choice, the entry's own, the defaults, else a plugin
## action's pad buttons (InputRouter.pad_defaults).
func bindings_of(action: String, entry: Dictionary) -> Array:
	if user_bindings.has(action) and user_bindings[action] is Array:
		return user_bindings[action].duplicate()
	var own: Dictionary = entry.get("bindings", {})
	if own.has(action):
		return Array(own[action])
	var defaults: Dictionary = data.get("default_bindings", {})
	if defaults.has(action):
		return Array(defaults[action])
	var out := []
	for button in input.pad_defaults(action):
		out.append(PAD[button])
	return out


## For every controller; saved.
func toggle_binding(action: String, binding: String, entry: Dictionary) -> void:
	var list := bindings_of(action, entry).duplicate()
	if binding in list:
		list.erase(binding)
	else:
		list.append(binding)
	user_bindings[action] = list
	_save("bindings", user_bindings.duplicate(true))  # a copy, or later changes would look saved
	_rebuild()


## Every action's, or only `actions`'.
func reset_bindings(actions: Variant = null) -> void:
	if actions == null:
		user_bindings = {}
	else:
		for action: String in actions:
			user_bindings.erase(action)
	_save("bindings", user_bindings.duplicate(true))
	_rebuild()


## A button, or an axis past the threshold.
func binding_on(device: int, binding: String) -> bool:
	if BUTTONS.has(binding):
		return Input.is_joy_button_pressed(device, BUTTONS[binding])
	var sign := 1.0
	var axis := binding
	if binding.ends_with("-") or binding.ends_with("+"):
		sign = -1.0 if binding.ends_with("-") else 1.0
		axis = binding.left(-1)
	if not AXES.has(axis):
		return false
	var value := Input.get_joy_axis(device, AXES[axis])
	if absf(value) <= threshold:
		if _devices.has(device):
			_devices[device]["armed"][axis] = true
		return false
	return value * sign > threshold and (not _devices.has(device) or _devices[device]["armed"].has(axis))


## Releases everything `device` holds; a button still held gives no new press.
func settle(device: int) -> void:
	input.release_source("joy%d" % device)
	if _devices.has(device):
		for binding: String in _devices[device]["by_binding"]:
			_devices[device]["state"][binding] = binding_on(device, binding)


func _on_joy_changed(device: int, connected: bool) -> void:
	_lights.erase(device)  # a controller connected anew shows its own colour
	if connected:
		_connect(device)
	else:
		_devices.erase(device)
		input.release_source("joy%d" % device)
		if last_device == device:
			last_device = -1


## Adds the entry's mapping under the device's own GUID when Godot lacks one.
func _connect(device: int) -> void:
	var ids := _ids(device)
	var entry := _identify(device, ids)
	var guid := Input.get_joy_guid(device)
	var mapping := str(entry.get("mapping", ""))
	if mapping != "" and not Input.is_joy_known(device):
		Input.add_joy_mapping("%s,%s,%s" % [guid, entry.get("name", "Controller"), mapping], true)
	print("[controllers] controller %d: %s as %s (GUID %s, USB %04x:%04x)" % [device, Input.get_joy_name(device), entry.get("name", "?"), guid, ids.x, ids.y])
	_devices[device] = {"entry": entry, "bindings": {}, "by_binding": {}, "state": {}, "timer": {}, "armed": {}}
	_rebuild_device(device)


func _rebuild() -> void:
	_action_count = input.revision
	for device: int in _devices:
		_rebuild_device(device)


func _rebuild_device(device: int) -> void:
	var dev: Dictionary = _devices[device]
	var bindings := {}
	var by := {}
	for action in input.order:
		var list := bindings_of(action, dev["entry"])
		if list.is_empty():
			continue
		bindings[action] = list
		for binding in list:
			var actions: PackedStringArray = by.get(binding, PackedStringArray())
			actions.append(action)
			by[binding] = actions
	# the actions no longer bound let go
	for action: String in dev["bindings"]:
		if not bindings.has(action):
			input.set_held(action, "joy%d" % device, false)
	dev["bindings"] = bindings
	dev["by_binding"] = by


## USB vendor and product: joy info, else the SDL GUID (bus, crc, vendor, 0,
## product as little-endian 16-bit hex words).
func _ids(device: int) -> Vector2i:
	var info := Input.get_joy_info(device)
	if info.has("vendor_id") and info.has("product_id"):
		return Vector2i(int(str(info["vendor_id"])), int(str(info["product_id"])))
	var guid := Input.get_joy_guid(device)
	if guid.length() >= 20:
		return Vector2i(_le16(guid.substr(8, 4)), _le16(guid.substr(16, 4)))
	return Vector2i.ZERO


static func _le16(hex: String) -> int:
	return (hex.substr(2, 2) + hex.substr(0, 2)).hex_to_int() if hex.is_valid_hex_number() else 0


## The first matching entry: vendor (and product, if listed) or part of the
## name; one without a match rule matches any.
func _identify(device: int, ids: Vector2i) -> Dictionary:
	var joy_name := Input.get_joy_name(device).to_lower()
	for entry: Dictionary in data["controllers"]:
		var rule: Dictionary = entry.get("match", {})
		if rule.is_empty():
			return entry
		var vendor := str(rule.get("vendor", ""))
		if vendor != "" and vendor.hex_to_int() == ids.x:
			var products: Array = rule.get("product", [])
			if products.is_empty() or products.any(func(p: String) -> bool: return p.hex_to_int() == ids.y):
				return entry
		for part in rule.get("name", []):
			if joy_name.contains(str(part).to_lower()):
				return entry
	return {"id": "unknown", "name": "Controller", "names": {}}


func _targets(device: int) -> Array:
	if device >= 0:
		return [device] if _devices.has(device) else []
	if _devices.has(last_device):
		return [last_device]
	return _devices.keys()
