class_name Controllers
extends RefCounted
## Game controllers (not in the original, whose joystick option is not ported): they feed the game's
## named actions (InputRouter) as the keyboard's keys do. Game makes one (Game.controllers) after its
## InputRouter, outside scripted launches, which take no controller; InputRouter.update runs frame
## each frame before the input_frame hook. No flags or env vars; kept in user://settings.cfg's
## [controllers]: bindings (action -> the controller buttons and stick directions bound to it, for the
## actions changed on the Controls pages), rumble and lights (on or off); the controller plugin's
## [plugin.controller] ones are taken over once (migrate).
##
## The controllers are data (res://input/controllers.json, its _doc says how): one entry each, matched
## by USB vendor and product or by name, with a mapping string for one Godot's SDL database lacks
## (added under the controller's own GUID, Input.get_joy_guid, so no GUID needs to be known in
## advance; an entry with "placeholder" warns that its mapping is a guess), the names of its buttons
## and its bindings over the defaults. Godot names the buttons by position, so one binding table
## serves them all.
## Each frame (frame): each binding (a button, or a stick or trigger past the threshold) of each
## connected controller is read; the actions bound to it are held while it is (InputRouter.set_held,
## the race's input bits from the sticks among them), and coming down it is a press (press_first:
## the menus' key code, the race's camera keys, Esc, the start sequence), repeated while held in the
## menus for the actions in "repeat" (moving through menus, the editor's cursor and scroll bars).
## The actions are read from the InputRouter when a controller connects and again whenever their
## number changes (plugins add theirs); a plugin's action is bound to the buttons its add_action names
## (pad: InputRouter.PAD_BUTTONS, through PAD) until the Controls pages change it. A stick or trigger
## counts only once it has been seen near its rest (within the threshold), so a raw axis resting at -1
## on a controller Godot has no mapping for holds nothing.
## Rumble: rumble(weak, strong, seconds, device = -1: the controller used last) and stop_rumble, also
## for plugins (the service "controller.rumble"); a crash, a fall into water and a finish of the
## player's drive (not a replay or the demo) rumble at the moment they happen (Game.race_end_kind
## turning from 0, watched each frame; race_event follows Game's race notifications).
## Sticks for plugins: stick(action, dead_zone) (the analog steering plugin), of the controllers whose
## action is not routed away (InputRouter.routed_action: another player's).
## Lights (Godot's Input.set_joy_light, controllers that have one; on by default): each controller's
## light the average colour of its player's car as picked in the menus (the car's menu shape, car0, in
## its paint: each face's palette colour weighted by its area, then raised to full brightness so the
## light shows its hue); a controller giving the second player's actions (routed_action: the split
## screen plugin's) the opponent's car while the opponent menu's Player 2 is picked (gameconfig
## human_opponent). Set again whenever a car, a paint, that pick or a controller changes; off, the
## lights are left as they are (Godot cannot give back a controller's own colour).
## The Controls pages (ControlsMenu) show the controllers connected, Rumble, Lights and Controller
## buttons (PadBindings, a binding source like the keyboard's; "Player 1 buttons" while another
## player's copies of actions are there, buttons_title).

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
## Every binding name, buttons then stick directions and triggers.
const BINDING_NAMES := ["a", "b", "x", "y", "back", "guide", "start", "leftstick", "rightstick",
	"leftshoulder", "rightshoulder", "dpup", "dpdown", "dpleft", "dpright", "misc1", "paddle1", "paddle2",
	"paddle3", "paddle4", "touchpad", "leftx-", "leftx+", "lefty-", "lefty+", "rightx-", "rightx+",
	"righty-", "righty+", "lefttrigger", "righttrigger"]

## Where the data is.
const DATA := "res://input/controllers.json"

var game: Game
var input: InputRouter
var settings: GameSettings
## controllers.json; {} when it cannot be read (then no controller is fed).
var data := {}
var threshold := 0.5
## Action -> the bindings chosen on the Controls pages (over the controllers' own).
var user_bindings := {}
var rumble_on := true
var lights_on := true
## The controller pressed last, -1 before any.
var last_device := -1
## The Controls pages wait for a button: nothing is fed meanwhile.
var capturing := false
## Device -> {entry, bindings: action -> Array, by_binding: name -> PackedStringArray, state, timer,
## armed: axis -> true once seen near its rest}.
var _devices := {}
var _repeat := {}
## The InputRouter's number of actions when the bindings were last built.
var _action_count := -1
## The player drives (race_start, race_restart, race_resume; not a replay or the demo) and the
## player's end seen so far (Game.race_end_kind).
var _driving := false
var _end_kind := 0
## The lights each controller shows (device -> Color), and each car and paint's light
## ("<id>/<paint>/<files version>" -> Color).
var _lights := {}
var _car_lights := {}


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
	var saved: Variant = settings.controller_value("bindings", {}) if settings != null else {}
	user_bindings = (saved as Dictionary).duplicate() if saved is Dictionary else {}
	rumble_on = bool(settings.controller_value("rumble", true)) if settings != null else true
	lights_on = bool(settings.controller_value("lights", true)) if settings != null else true
	Input.joy_connection_changed.connect(_on_joy_changed)
	for device in Input.get_connected_joypads():
		_connect(device)


## The controller plugin's settings ([plugin.controller] bindings, rumble) taken over once, its
## analog steering (steering, dead_zone) given to the analog steering plugin, and the old entries and
## the plugin's switch forgotten.
static func migrate(game_settings: GameSettings) -> void:
	if game_settings == null:
		return
	for key in ["bindings", "rumble"]:
		if game_settings.has_value("plugin.controller", key) and not game_settings.has_value("controllers", key):
			game_settings.set_controller_value(key, game_settings.plugin_option("controller", key))
	if game_settings.plugin_option("controller", "steering", false) == true and not game_settings.has_plugin_switch("analog_steering"):
		game_settings.set_plugin_enabled("analog_steering", true)
	if game_settings.has_value("plugin.controller", "dead_zone") and not game_settings.has_value("plugin.analog_steering", "dead_zone"):
		game_settings.set_plugin_option("analog_steering", "dead_zone", game_settings.plugin_option("controller", "dead_zone"))
	for key in ["bindings", "rumble", "steering", "dead_zone"]:
		game_settings.forget("plugin.controller", key)
	game_settings.forget("plugins", "controller")


## At quit: no more connection news, no rumble.
func quit() -> void:
	if Input.joy_connection_changed.is_connected(_on_joy_changed):
		Input.joy_connection_changed.disconnect(_on_joy_changed)
	stop_rumble()


## Game's race notification `hook` (race_start, race_restart, race_resume, replay_start, race_end).
func race_event(hook: String) -> void:
	match hook:
		"race_start", "race_restart", "race_resume":
			_driving = true
			_end_kind = game.race_end_kind()
		"replay_start":
			_driving = false
		"race_end":
			_watch_end()
			_driving = false


func frame(delta: float) -> void:
	_watch_end()
	_update_lights()
	if input.order.size() != _action_count:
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


## The Controls page's line of the controllers connected.
func devices_label() -> String:
	var names := PackedStringArray()
	for device: int in _devices:
		names.append(str(_devices[device]["entry"].get("name", "Controller")))
	return "Controllers: " + (", ".join(names) if not names.is_empty() else "none connected")


## The Controller buttons entry's and pages' name: "Player 1 buttons" while another player's copies of
## actions are there (add_action's "mirrors": the split screen plugin's player 2), which pages of their
## own edit.
func buttons_title() -> String:
	return "Player 1 buttons" if input.has_mirrors() else "Controller buttons"


## The stick bound to `action` (its "<axis>+" binding; "-" turns it round) of the controller moved
## furthest out of `dead_zone` (0 to 1), of those whose `action` is not another player's (routed
## away): [found, its place -1 to 1]; found is false with no such stick connected, bound and seen at
## rest.
func stick(action: String, dead_zone: float) -> Array:
	var found := false
	var best := 0.0
	for device: int in _devices:
		if input.routed_action("joy%d" % device, action) != action:
			continue  # another player's controller (InputRouter.route_source: split screen)
		var dev: Dictionary = _devices[device]
		var axis := ""
		var sign := 1.0
		for binding: String in dev["bindings"].get(action, []):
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
		var out := 0.0 if absf(a) <= dead_zone else signf(a) * minf((absf(a) - dead_zone) / maxf(1.0 - dead_zone, 0.01), 1.0)
		if absf(out) > absf(best):
			best = out
	return [found, best]


## The player's crash, fall into water or finish rumbles in the frame it happens.
func _watch_end() -> void:
	if not _driving or game == null:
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


func _save(key: String, value: Variant) -> void:
	if settings != null:
		settings.set_controller_value(key, value)


## Rumble (also the service "controller.rumble" for plugins): controller `device` (-1: the one used last, else every one) shakes for `seconds`,
## its weak (high-frequency) and strong (low) motors at 0 to 1; nothing while rumble is off.
func rumble(weak: float, strong: float, seconds: float, device := -1) -> void:
	if not rumble_on:
		return
	for d in _targets(device):
		Input.start_joy_vibration(d, clampf(weak, 0.0, 1.0), clampf(strong, 0.0, 1.0), seconds)


func stop_rumble(device := -1) -> void:
	for d in _targets(device):
		Input.stop_joy_vibration(d)


func set_lights(on: bool) -> void:
	lights_on = on
	_save("lights", on)
	_lights.clear()


## Each controller's light its player's car's colour (the header's Lights), set when it changes.
func _update_lights() -> void:
	var menus: Menus = game.plugins.menus if game != null and game.plugins != null else null
	if menus == null or not lights_on:
		return
	var config := menus.config
	var own := _car_light(menus, str(config["car"]), int(config["paint"]))
	var second := Color.BLACK
	if bool(config.get("human_opponent", false)) and int(config["opponent"]) != 0:
		var opp := str(config["opp_car"])
		second = _car_light(menus, opp if opp != "" else str(config["car"]), int(config["opp_paint"]))
	for device: int in _devices:
		var colour := second if input.routed_action("joy%d" % device, "race_accelerate") != "race_accelerate" else own
		if _lights.get(device) != colour and Input.has_joy_light(device):
			Input.set_joy_light(device, colour)
		_lights[device] = colour


## Car `id`'s light in paint `paint`: its menu shape's faces' palette colours weighted by their area,
## raised to full brightness (white for a car that cannot be read).
func _car_light(menus: Menus, id: String, paint: int) -> Color:
	var key := "%s/%d/%d" % [id, paint, GameFiles.version]  # a plugin's game files change cars
	if _car_lights.has(key):
		return _car_lights[key]
	var colour := Color.WHITE
	var dir := StuntsData.car_dir(menus.screen.data_dir, id)
	var shape := StuntsData.load_car_chunk(dir, id, "car0")
	var palette := menus.screen.palette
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


func set_rumble(on: bool) -> void:
	rumble_on = on
	_save("rumble", on)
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
	for button in input.pad_defaults(action):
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
	_save("bindings", user_bindings.duplicate(true))  # a copy: the settings would keep this very dictionary, and a later change would then look saved already
	_rebuild()


## Every action's controller bindings back to the controllers' own, or only those of `actions`.
func reset_bindings(actions: Variant = null) -> void:
	if actions == null:
		user_bindings = {}
	else:
		for action: String in actions:
			user_bindings.erase(action)
	_save("bindings", user_bindings.duplicate(true))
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
	input.release_source("joy%d" % device)
	if _devices.has(device):
		for binding: String in _devices[device]["by_binding"]:
			_devices[device]["state"][binding] = binding_on(device, binding)


func _on_joy_changed(device: int, connected: bool) -> void:
	_lights.erase(device)  # set again (a controller connected anew shows its own colour)
	if connected:
		_connect(device)
	else:
		_devices.erase(device)
		input.release_source("joy%d" % device)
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
			push_warning("[controllers] controller %d (%s): its mapping is a placeholder, see controllers.json" % [device, entry.get("name", "")])
	print("[controllers] controller %d: %s as %s (GUID %s, USB %04x:%04x)" % [device, Input.get_joy_name(device), entry.get("name", "?"), guid, ids.x, ids.y])
	_devices[device] = {"entry": entry, "bindings": {}, "by_binding": {}, "state": {}, "timer": {}, "armed": {}}
	_rebuild_device(device)


func _rebuild() -> void:
	_action_count = input.order.size()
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
