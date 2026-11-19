extends StuntsPlugin
## The controller plugin (a default plugin, res://plugins/controller/): game controllers feed the
## game's named actions (InputRouter, game.input) as the keyboard's keys do. No flags or env vars;
## its options are in user://settings.cfg's [plugin.controller]: bindings (action -> the controller
## buttons and stick directions bound to it, for the actions changed on the Controls pages) and rumble
## (on or off).
##
## The controllers are data (controllers.json, its _doc says how): one entry each, matched by USB
## vendor and product or by name, with a mapping string for one Godot's SDL database lacks (added
## under the controller's own GUID, Input.get_joy_guid, so no GUID needs to be known in advance; an
## entry with "placeholder" warns that its mapping is a guess), the names of its buttons and its bindings over the
## defaults. Godot names the buttons by position, so one binding table serves them all.
## Each frame (input_frame): each binding (a button, or a stick or trigger past the threshold) of each
## connected controller is read; the actions bound to it are held while it is (InputRouter.set_held,
## the race's input bits from the sticks among them), and coming down it is a press (press_first:
## the menus' key code, the race's camera keys, Esc, the start sequence), repeated while held in the
## menus for the actions in "repeat" (moving through menus, the editor's cursor and scroll bars).
## The actions are read from game.input when a controller connects and again whenever their number
## changes (plugins loaded after this one add theirs); a plugin's action is bound to the buttons its
## add_action names (pad: InputRouter.PAD_BUTTONS, through PAD) until the Controls pages change it. A stick or trigger counts only once it has
## been seen near its rest (within the threshold), so a raw axis resting at -1 on a controller
## Godot has no mapping for holds nothing.
## Rumble: the service "controller.rumble" (rumble(weak, strong, seconds, device = -1: the controller
## used last), stop_rumble(device = -1)) for other plugins; here a crash, a fall into water and a
## finish of the player's drive (not a replay or the demo) rumble at the moment they happen
## (Game.race_end_kind turning from 0, watched each frame).
## Analog steering (option "steering", a race option, a bool: off by default; "dead_zone", 0 to 50 % of
## the stick's travel): while it is on the plugin is a sim plugin (no high scores, its replays need it
## on) and wraps upd_statef20_from_steer_input (the player's car; a second player's steers by its
## buttons). Each frame the stick bound to Steer right (its "<axis>+" binding; "-" turns it round) of
## the controller moved furthest, of those whose Steer right is not routed away (InputRouter.routed_action: another player's), gives the tick value "controller.steer" (InputRouter.add_tick_value, 8 bits, recorded):
## 0 no stick (none connected, bound or seen at rest), else 128 + the stick's place out of its dead
## zone, -127 to 127, which makes the target angle place * 240 / 127 (truncated). The wheel
## moves towards the target as the original moves it while the key that way is held (the speed's step
## from SteerTable, four times across the centre, the original's clamps) and stops on it; the stick in
## its dead zone leaves the tick to the original (the keys, the wheel's return). A stick out of its dead
## zone goes before the keys. A change of setting during a race applies once it is over.
## Lights (option "lights", a bool, on by default; Godot's Input.set_joy_light, controllers that have
## one): each controller's light the average colour of its player's car as picked in the menus (the
## car's menu shape, car0, in its paint: each face's palette colour weighted by its area, then raised
## to full brightness so the light shows its hue); a controller giving the second player's actions
## (InputRouter.routed_action: the split screen plugin's) the opponent's car while the opponent menu's
## Player 2 is picked (gameconfig human_opponent), else dark. Set again whenever a car, a paint, that
## pick or a controller changes; off, the lights are left as they are (Godot cannot give back a
## controller's own colour).
## The game's Controls pages (ControlsMenu, from the Options menu) get its entries (Menus.add_control):
## the controllers connected, rumble on or off, the lights, the steering, its dead zone and Controller buttons,
## which shows each action's controller buttons as the game shows its keys (pad_bindings.gd, a
## binding source for ControlsMenu.edit). The keyboard's keys are the game's own pages.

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
## InputRouter.PAD_BUTTONS (a plugin action's default buttons, add_action's pad) -> the binding names.
const PAD := {
	"face_bottom": "a", "face_right": "b", "face_left": "x", "face_top": "y", "shoulder_left": "leftshoulder",
	"shoulder_right": "rightshoulder", "trigger_left": "lefttrigger", "trigger_right": "righttrigger",
	"stick_left": "leftstick", "stick_right": "rightstick", "dpad_up": "dpup", "dpad_down": "dpdown",
	"dpad_left": "dpleft", "dpad_right": "dpright", "start": "start", "select": "back", "guide": "guide",
	"left_stick_up": "lefty-", "left_stick_down": "lefty+", "left_stick_left": "leftx-",
	"left_stick_right": "leftx+", "right_stick_up": "righty-", "right_stick_down": "righty+",
	"right_stick_left": "rightx-", "right_stick_right": "rightx+",
}
## Analog steering: the option, the dead zone option, the tick value and its width.
const STEERING := "steering"
const DEAD_ZONE := "dead_zone"
const LIGHTS := "lights"
const STEER_VALUE := "controller.steer"
const STEER_BITS := 8
## Every binding name, buttons then stick directions and triggers.
const BINDING_NAMES := ["a", "b", "x", "y", "back", "guide", "start", "leftstick", "rightstick",
	"leftshoulder", "rightshoulder", "dpup", "dpdown", "dpleft", "dpright", "misc1", "paddle1", "paddle2",
	"paddle3", "paddle4", "touchpad", "leftx-", "leftx+", "lefty-", "lefty+", "rightx-", "rightx+",
	"righty-", "righty+", "lefttrigger", "righttrigger"]

## controllers.json.
var data := {}
var threshold := 0.5
## Action -> the bindings chosen on the Controls pages (over the controllers' own).
var user_bindings := {}
var rumble_on := true
## The controller pressed last, -1 before any.
var last_device := -1
## The Controls pages wait for a button: nothing is fed meanwhile.
var capturing := false
## Device -> {entry, bindings: action -> Array, by_binding: name -> PackedStringArray, state, timer,
## armed: axis -> true once seen near its rest}.
var _devices := {}
var _repeat := {}
## game.input's number of actions when the bindings were last built.
var _action_count := -1
## The player drives (race_start, race_restart, race_resume; not a replay or the demo) and the
## player's end seen so far (Game.race_end_kind).
var _driving := false
var _end_kind := 0
## The steering wrap is on (_apply_steering), and a setting changed during a race waits for its end.
var _steer_wrapped := false
var _steer_pending := false
## The menus (_menus_ready), for the cars picked; the lights each controller shows (device -> Color),
## and each car and paint's light ("<id>/<paint>" -> Color).
var _menus: Menus
var _lights := {}
var _car_lights := {}


func _plugin_loaded() -> void:
	var d: Variant = read_json("controllers.json")
	if not (d is Dictionary) or not ((d as Dictionary).get("controllers") is Array):
		fail("controllers.json is missing or not readable")
		return
	data = d
	threshold = float(data.get("threshold", 0.5))
	for action in data.get("repeat", []):
		_repeat[str(action)] = true
	var saved: Variant = get_option("bindings", {})
	user_bindings = (saved as Dictionary).duplicate() if saved is Dictionary else {}
	rumble_on = bool(get_option("rumble", true))
	declare_option(STEERING, {"type": "bool", "label": "Analog steering", "default": false, "race": true})
	declare_option(DEAD_ZONE, {"type": "int", "label": "Stick dead zone %", "min": 0, "max": 50, "step": 5, "default": 15, "race": false})
	declare_option(LIGHTS, {"type": "bool", "label": "Lights in the car's colour", "default": true, "race": false})
	_apply_steering()
	provide("controller.rumble", self)
	Input.joy_connection_changed.connect(_on_joy_changed)
	for device in Input.get_connected_joypads():
		_connect(device)


func _menus_ready(menus: Menus) -> void:
	_menus = menus
	menus.add_control({"id": "controller.devices", "label": _devices_label}, "keys")
	menus.add_control({"id": "controller.rumble", "label": func() -> String: return "Rumble: " + ("On" if rumble_on else "Off"),
		"run": func(_menu: ControlsMenu, _config: Dictionary) -> Variant:
			set_rumble(not rumble_on)
			rumble(0.3, 0.6, 0.3)
			return null}, "keys")
	menus.add_control({"id": "controller.lights", "label": func() -> String: return "Lights: " + ("Car colour" if bool(get_option(LIGHTS)) else "Off"),
		"run": func(_menu: ControlsMenu, _config: Dictionary) -> Variant:
			set_option(LIGHTS, not bool(get_option(LIGHTS)))
			_lights.clear()
			return null}, "keys")
	menus.add_control({"id": "controller.steering", "label": func() -> String: return "Analog steering: " + ("On" if steering() else "Off"),
		"run": func(_menu: ControlsMenu, _config: Dictionary) -> Variant:
			set_steering(not steering())
			return null}, "keys")
	menus.add_control({"id": "controller.dead_zone", "label": func() -> String: return "Stick dead zone: %d%%" % dead_zone(),
		"run": func(_menu: ControlsMenu, _config: Dictionary) -> Variant:
			set_dead_zone((dead_zone() + 5) % 55)
			return null}, "keys")
	menus.add_control({"id": "controller.buttons", "label": buttons_title,
		"run": func(menu: ControlsMenu, _config: Dictionary) -> Variant:
			# made for each visit, so that it and the plugin do not hold each other
			await menu.edit((load(path("pad_bindings.gd")) as GDScript).new(self))
			return null})


## The Controller buttons entry's and pages' name: "Player 1 buttons" while another player's copies of
## actions are there (add_action's "mirrors": the split screen plugin's player 2), which pages of their
## own edit.
func buttons_title() -> String:
	return "Player 1 buttons" if game.input.has_mirrors() else "Controller buttons"


## The Controls page's line of the controllers connected.
func _devices_label() -> String:
	var names := PackedStringArray()
	for device: int in _devices:
		names.append(str(_devices[device]["entry"].get("name", "Controller")))
	return "Controllers: " + (", ".join(names) if not names.is_empty() else "none connected")


func _game_quit() -> void:
	if Input.joy_connection_changed.is_connected(_on_joy_changed):
		Input.joy_connection_changed.disconnect(_on_joy_changed)
	stop_rumble()


## Switched off on the Plugins page: as at quit, and every controller's held actions let go (the host
## takes its service and its Controls entries away).
func _plugin_unloading() -> void:
	_game_quit()
	_menus = null
	for device: int in _devices:
		game.input.release_source("joy%d" % device)
	_devices.clear()


func _input_frame(input: InputRouter, delta: float) -> void:
	_watch_end()
	_update_lights(input)
	if _steer_pending:
		_apply_steering()
	if input.order.size() != _action_count:
		_rebuild()
	if _steer_wrapped:
		input.set_tick_value(STEER_VALUE, 0 if capturing else _stick_value())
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


## Each controller's light its player's car's colour (the header's Lights), set when it changes.
func _update_lights(input: InputRouter) -> void:
	if _menus == null or not bool(get_option(LIGHTS)):
		return
	var config := _menus.config
	var own := _car_light(str(config["car"]), int(config["paint"]))
	var second := Color.BLACK
	if bool(config.get("human_opponent", false)) and int(config["opponent"]) != 0:
		var opp := str(config["opp_car"])
		second = _car_light(opp if opp != "" else str(config["car"]), int(config["opp_paint"]))
	for device: int in _devices:
		var colour := second if input.routed_action("joy%d" % device, "race_accelerate") != "race_accelerate" else own
		if _lights.get(device) != colour and Input.has_joy_light(device):
			Input.set_joy_light(device, colour)
		_lights[device] = colour


## Car `id`'s light in paint `paint`: its menu shape's faces' palette colours weighted by their area,
## raised to full brightness (white for a car that cannot be read).
func _car_light(id: String, paint: int) -> Color:
	var key := "%s/%d/%d" % [id, paint, GameFiles.version]  # a plugin's game files change cars
	if _car_lights.has(key):
		return _car_lights[key]
	var colour := Color.WHITE
	var dir := StuntsData.car_dir(_menus.screen.data_dir, id)
	var shape := StuntsData.load_car_chunk(dir, id, "car0")
	var palette := _menus.screen.palette
	if shape != null and shape.num_paints > 0 and palette.size() >= 256:
		var sum := Vector3.ZERO
		var weight := 0.0
		for prim: Dictionary in shape.prims:
			var idx: PackedInt32Array = prim["indices"]
			var type := int(prim["type"])
			if type < 3 or type >= StuntsShape.PRIM_SPHERE or idx.size() < 3:
				continue  # particles, lines, spheres and wheels have no face to weigh
			var material := int((prim["materials"] as PackedByteArray)[paint % shape.num_paints])
			if material < MaterialColors.PATTERN_MASK.size() and int(MaterialColors.PATTERN_MASK[material]) == 0:
				continue  # see-through
			var area := 0.0
			for k in range(1, idx.size() - 1):
				area += (shape.verts[idx[k]] - shape.verts[idx[0]]).cross(shape.verts[idx[k + 1]] - shape.verts[idx[0]]).length() / 2.0
			var index: int = MaterialColors.PALETTE_INDEX[material] if material < MaterialColors.PALETTE_INDEX.size() else material
			var c := palette[index & 0xFF]
			sum += Vector3(c.r, c.g, c.b) * area
			weight += area
		if weight > 0.0:
			var mean := sum / weight
			var top := maxf(mean.x, maxf(mean.y, mean.z))
			if top > 0.0:
				colour = Color(mean.x / top, mean.y / top, mean.z / top)
	_car_lights[key] = colour
	return colour


func _option_changed(plugin_id: String, key: String, _value: Variant) -> void:
	if plugin_id == info.id and key == STEERING:
		_apply_steering()


## The steering setting (settings.cfg's, not a race's) and its dead zone, for the Controls pages.
func steering() -> bool:
	var v: Variant = game.settings.plugin_option(info.id, STEERING, false) if game != null and game.settings != null else false
	return v is bool and v


func set_steering(on: bool) -> void:
	set_option(STEERING, on)
	_apply_steering()


func dead_zone() -> int:
	return int(get_option(DEAD_ZONE))


func set_dead_zone(percent: int) -> void:
	set_option(DEAD_ZONE, clampi(percent, 0, 50))


## The wrap and the tick value there while the setting is not Off, gone while it is (a sim plugin only
## then); during a race, once it is over.
func _apply_steering() -> void:
	if game != null and game.in_race():
		_steer_pending = true
		return
	_steer_pending = false
	var on := steering()
	if on == _steer_wrapped:
		return
	_steer_wrapped = on
	if on:
		wrap_routine("upd_statef20_from_steer_input", _analog_steer)
		if game != null and game.input != null:
			game.input.add_tick_value(STEER_VALUE, STEER_BITS, info.id)
	else:
		unjoin_routine("upd_statef20_from_steer_input", _analog_steer)
		if game != null and game.input != null:
			game.input.remove_tick_value(STEER_VALUE)


## This frame's tick value: the stick bound to Steer right of the controller moved furthest out of
## its dead zone, 128 + its place (-127 to 127); 128 at rest; 0 with no such stick.
func _stick_value() -> int:
	var zone := dead_zone() / 100.0
	var found := false
	var best := 0.0
	for device: int in _devices:
		if game.input.routed_action("joy%d" % device, "race_right") != "race_right":
			continue  # another player's controller (InputRouter.route_source: split screen)
		var dev: Dictionary = _devices[device]
		var axis := ""
		var sign := 1.0
		for binding: String in dev["bindings"].get("race_right", []):
			if (binding.ends_with("+") or binding.ends_with("-")) and AXES.has(binding.left(-1)):
				axis = binding.left(-1)
				sign = 1.0 if binding.ends_with("+") else -1.0
				break
		if axis.is_empty():
			continue
		var a := Input.get_joy_axis(device, AXES[axis]) * sign
		if absf(a) <= threshold:
			dev["armed"][axis] = true
		if not dev["armed"].has(axis):
			continue
		found = true
		var out := 0.0 if absf(a) <= zone else signf(a) * minf((absf(a) - zone) / maxf(1.0 - zone, 0.01), 1.0)
		if absf(out) > absf(best):
			best = out
	return 128 + roundi(best * 127.0) if found else 0


## upd_statef20_from_steer_input wrapped (the player's car, each tick): the tick's stick (its
## recorded tick value) as the header says, else the original.
func _analog_steer(car: CarSim, steer: int, original: Callable) -> void:
	if car.is_opponent:  # a second player's car (CarSim.human) steers by its own keys
		original.call(car, steer)
		return
	var raw := game.input.tick_value(STEER_VALUE, STEER_BITS, car.state.plugin_bits) if game != null and game.input != null else 0
	if not bool(get_option(STEERING)) or raw == 0 or raw == 128:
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


func _race_start(_race: Dictionary) -> void:
	_drive_on()


func _race_restart(_race: Dictionary) -> void:
	_drive_on()


func _race_resume(_race: Dictionary) -> void:
	_drive_on()


func _replay_start(_race: Dictionary) -> void:
	_driving = false


func _race_end(_race: Dictionary) -> void:
	_watch_end()
	_driving = false


func _drive_on() -> void:
	_driving = true
	_end_kind = game.race_end_kind()


## The player's crash, fall into water or finish rumbles in the frame it happens.
func _watch_end() -> void:
	if not _driving:
		return
	var kind: int = game.race_end_kind()
	if kind == _end_kind:
		return
	_end_kind = kind
	match kind:
		1:
			rumble(0.5, 1.0, 0.6)  # a crash
		2:
			rumble(0.8, 0.3, 0.8)  # into water
		3:
			rumble(0.25, 0.0, 0.3)  # the finish


## Rumble service: controller `device` (-1: the one used last, else every one) shakes for `seconds`,
## its weak (high-frequency) and strong (low) motors at 0 to 1; nothing while rumble is off.
func rumble(weak: float, strong: float, seconds: float, device := -1) -> void:
	if not rumble_on:
		return
	for d in _targets(device):
		Input.start_joy_vibration(d, clampf(weak, 0.0, 1.0), clampf(strong, 0.0, 1.0), seconds)


func stop_rumble(device := -1) -> void:
	for d in _targets(device):
		Input.stop_joy_vibration(d)


func set_rumble(on: bool) -> void:
	rumble_on = on
	set_option("rumble", on)
	if not on:
		stop_rumble()


## The connected controllers, in the order Godot numbers them.
func devices() -> Array:
	return _devices.keys()


## Controller `device`'s entry of controllers.json.
func entry_of(device: int) -> Dictionary:
	return _devices[device]["entry"] if _devices.has(device) else {}


## Binding `binding`'s name on controller `device`'s entry (its names, then common_names).
func binding_label(binding: String, entry: Dictionary) -> String:
	var names: Dictionary = entry.get("names", {})
	var common: Dictionary = data.get("common_names", {})
	return str(names.get(binding, common.get(binding, binding)))


## The bindings of `action` on a controller of `entry`: the Controls pages' choice, the entry's own,
## the defaults, else the buttons a plugin's action names (InputRouter.pad_defaults, through PAD).
func bindings_of(action: String, entry: Dictionary) -> Array:
	if user_bindings.has(action):
		return Array(user_bindings[action])
	var own: Dictionary = entry.get("bindings", {})
	if own.has(action):
		return Array(own[action])
	var defaults: Dictionary = data.get("default_bindings", {})
	if defaults.has(action):
		return Array(defaults[action])
	var out := []
	for button in game.input.pad_defaults(action):
		out.append(PAD[button])
	return out


## `binding` added to `action`'s bindings, or taken off when it is there (for every controller),
## and saved.
func toggle_binding(action: String, binding: String, entry: Dictionary) -> void:
	var list := bindings_of(action, entry).duplicate()
	if binding in list:
		list.erase(binding)
	else:
		list.append(binding)
	user_bindings[action] = list
	set_option("bindings", user_bindings.duplicate(true))  # a copy: the settings would keep this very dictionary, and a later change would then look saved already
	_rebuild()


## Every action's controller bindings back to the controllers' own, or only those of `actions`.
func reset_bindings(actions: Variant = null) -> void:
	if actions == null:
		user_bindings = {}
	else:
		for action: String in actions:
			user_bindings.erase(action)
	set_option("bindings", user_bindings.duplicate(true))
	_rebuild()


## Binding `binding` is held on controller `device` (a button, or an axis past the threshold).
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


## Everything controller `device` holds let go (InputRouter.release_source) and its bindings taken as
## they are now, so that a button held stays without a press.
func settle(device: int) -> void:
	game.input.release_source("joy%d" % device)
	if _devices.has(device):
		for binding: String in _devices[device]["by_binding"]:
			_devices[device]["state"][binding] = binding_on(device, binding)


func _on_joy_changed(device: int, connected: bool) -> void:
	_lights.erase(device)  # set again (a controller connected anew shows its own colour)
	if connected:
		_connect(device)
	else:
		_devices.erase(device)
		game.input.release_source("joy%d" % device)
		if last_device == device:
			last_device = -1


## Controller `device` known: its entry, its mapping added when Godot lacks one, its bindings.
func _connect(device: int) -> void:
	var ids := _ids(device)
	var entry := _identify(device, ids)
	var guid := Input.get_joy_guid(device)
	var mapping := str(entry.get("mapping", ""))
	if mapping != "" and not Input.is_joy_known(device):
		Input.add_joy_mapping("%s,%s,%s" % [guid, entry.get("name", "Controller"), mapping], true)
		if entry.has("placeholder"):
			log_warning("controller %d (%s): its mapping is a placeholder, see controllers.json" % [device, entry.get("name", "")])
	log_info("controller %d: %s as %s (GUID %s, USB %04x:%04x)" % [device, Input.get_joy_name(device), entry.get("name", "?"), guid, ids.x, ids.y])
	_devices[device] = {"entry": entry, "bindings": {}, "by_binding": {}, "state": {}, "timer": {}, "armed": {}}
	_rebuild_device(device)


func _rebuild() -> void:
	_action_count = game.input.order.size()
	for device: int in _devices:
		_rebuild_device(device)


func _rebuild_device(device: int) -> void:
	var dev: Dictionary = _devices[device]
	var bindings := {}
	var by := {}
	for action in game.input.order:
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
			game.input.set_held(action, "joy%d" % device, false)
	dev["bindings"] = bindings
	dev["by_binding"] = by


## The controller's USB vendor and product: Godot's joy info, else from its SDL GUID (bus, crc,
## vendor, 0, product, little-endian 16-bit words in hex).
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


## The first entry of controllers.json that matches: its vendor (and product, when it lists any), or
## a part of the controller's name; one without a match rule matches any.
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
