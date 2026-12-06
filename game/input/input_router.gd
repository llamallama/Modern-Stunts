class_name InputRouter
extends Node
## Every input as named actions (not in the original); keyboard and mouse alone
## give the original's key codes and input byte (docs/plugins/input.md).

## Codes from here on are the router's own, for actions the original has no key
## for (the track editor's scroll bar steps).
const BIOS_END := 0x10000
## Shared by all plugins' non-cosmetic actions and tick values.
const PLUGIN_BITS := 63
const SCROLL_LEFT_CODE := BIOS_END
const SCROLL_RIGHT_CODE := BIOS_END + 1
const SCROLL_UP_CODE := BIOS_END + 2
const SCROLL_DOWN_CODE := BIOS_END + 3
const MODIFIERS := KEY_MASK_SHIFT | KEY_MASK_CTRL | KEY_MASK_ALT | KEY_MASK_META
const GROUPS := ["race", "camera", "replay", "menu", "editor", "pointer", "window", "debug", "plugin"]
const RACE_GROUPS := ["race", "camera", "debug"]
## menu_groups at the start, and in dialogs.
const MENU_GROUPS := ["menu"]
## Groups read at the same time: the Controls pages warn of a key bound twice
## within one. The editor and replay panel cameras share menu keys on purpose.
const CONTEXTS := {
	"race": ["race", "camera", "debug", "window", "plugin"],
	"replay panel": ["replay", "menu", "window", "plugin"],
	"menus": ["menu", "window", "plugin"],
	"track editor": ["editor", "window", "plugin"],
}
const ACTIONS := {
	"race_accelerate": {"group": "race", "label": "Accelerate", "keys": ["Up"], "bit": CarSim.INPUT_ACCELERATE},
	"race_brake": {"group": "race", "label": "Brake", "keys": ["Down"], "bit": CarSim.INPUT_BRAKE},
	"race_left": {"group": "race", "label": "Steer left", "keys": ["Left"], "bit": CarSim.INPUT_STEER_LEFT},
	"race_right": {"group": "race", "label": "Steer right", "keys": ["Right"], "bit": CarSim.INPUT_STEER_RIGHT},
	"race_shift_up": {"group": "race", "label": "Shift up", "keys": ["Space"], "bit": CarSim.INPUT_SHIFT_UP},
	"race_shift_down": {"group": "race", "label": "Shift down", "keys": ["Enter", "Kp Enter"], "bit": CarSim.INPUT_SHIFT_DOWN},
	"race_escape": {"group": "race", "label": "End the drive", "keys": ["Escape"], "code": 0x1B},
	"camera_cycle": {"group": "camera", "label": "Next camera", "keys": ["C"], "code": 0x63},
	"camera_dashboard": {"group": "camera", "label": "Dashboard", "keys": ["D"], "code": 0x64},
	"camera_follow": {"group": "camera", "label": "Follow opponent", "keys": ["T"], "code": 0x74},
	"camera_1": {"group": "camera", "label": "Camera: inside", "keys": ["F1"], "code": 0x3B00},
	"camera_2": {"group": "camera", "label": "Camera: tracking", "keys": ["F2"], "code": 0x3C00},
	"camera_3": {"group": "camera", "label": "Camera: chase", "keys": ["F3"], "code": 0x3D00},
	"camera_4": {"group": "camera", "label": "Camera: TV", "keys": ["F4"], "code": 0x3E00},
	"replay_bar": {"group": "replay", "label": "Replay bar", "keys": ["R"], "code": 0x72},
	"replay_zoom_in": {"group": "replay", "label": "Zoom in", "keys": ["Shift+Equal", "Plus", "Kp Add"], "code": 0x2B},
	"replay_zoom_out": {"group": "replay", "label": "Zoom out", "keys": ["Minus", "Kp Subtract"], "code": 0x2D},
	"replay_turn": {"group": "replay", "label": "Turn the camera (held)", "keys": ["Ctrl"]},
	"menu_up": {"group": "menu", "label": "Up", "keys": ["Up"], "code": 0x4800},
	"menu_down": {"group": "menu", "label": "Down", "keys": ["Down"], "code": 0x5000},
	"menu_left": {"group": "menu", "label": "Left", "keys": ["Left"], "code": 0x4B00},
	"menu_right": {"group": "menu", "label": "Right", "keys": ["Right"], "code": 0x4D00},
	"menu_accept": {"group": "menu", "label": "Enter", "keys": ["Enter", "Kp Enter"], "code": 0x0D},
	"menu_select": {"group": "menu", "label": "Space", "keys": ["Space"], "code": 0x20},
	"menu_back": {"group": "menu", "label": "Esc", "keys": ["Escape"], "code": 0x1B},
	# a text field reads each key as itself (text_entry), so no key can bind it
	"menu_next_field": {"group": "menu", "label": "Next field", "keys": [], "code": 0x09, "buttons_only": true},
	"menu_home": {"group": "menu", "label": "Home", "keys": ["Home"], "code": 0x4700},
	"menu_end": {"group": "menu", "label": "End", "keys": ["End"], "code": 0x4F00},
	"editor_up": {"group": "editor", "label": "Cursor up", "keys": ["Up"], "code": 0x4800},
	"editor_down": {"group": "editor", "label": "Cursor down", "keys": ["Down"], "code": 0x5000},
	"editor_left": {"group": "editor", "label": "Cursor left", "keys": ["Left"], "code": 0x4B00},
	"editor_right": {"group": "editor", "label": "Cursor right", "keys": ["Right"], "code": 0x4D00},
	"editor_home": {"group": "editor", "label": "View corner", "keys": ["Home"], "code": 0x4700},
	"editor_place": {"group": "editor", "label": "Place / pick", "keys": ["Enter", "Kp Enter"], "code": 0x0D},
	"editor_switch": {"group": "editor", "label": "Map / box", "keys": ["Space", "Insert"], "code": 0x20},
	"editor_check": {"group": "editor", "label": "Check the track", "keys": ["C"], "code": 0x63},
	"editor_next_category": {"group": "editor", "label": "Next category", "keys": ["Shift+Equal", "Plus", "Kp Add"], "code": 0x2B},
	"editor_prev_category": {"group": "editor", "label": "Category before", "keys": ["Minus", "Kp Subtract"], "code": 0x2D},
	"editor_terrain": {"group": "editor", "label": "Terrain", "keys": ["Shift+F1"], "code": 0x5400},
	"editor_category_1": {"group": "editor", "label": "Category 1", "keys": ["F1"], "code": 0x3B00},
	"editor_category_2": {"group": "editor", "label": "Category 2", "keys": ["F2"], "code": 0x3C00},
	"editor_category_3": {"group": "editor", "label": "Category 3", "keys": ["F3"], "code": 0x3D00},
	"editor_category_4": {"group": "editor", "label": "Category 4", "keys": ["F4"], "code": 0x3E00},
	"editor_category_5": {"group": "editor", "label": "Category 5", "keys": ["F5"], "code": 0x3F00},
	"editor_category_6": {"group": "editor", "label": "Category 6", "keys": ["F6"], "code": 0x4000},
	"editor_category_7": {"group": "editor", "label": "Category 7", "keys": ["F7"], "code": 0x4100},
	"editor_category_8": {"group": "editor", "label": "Category 8", "keys": ["F8"], "code": 0x4200},
	"editor_category_9": {"group": "editor", "label": "Category 9", "keys": ["F9"], "code": 0x4300},
	"editor_category_10": {"group": "editor", "label": "Category 10", "keys": ["F10"], "code": 0x4400},
	"editor_scroll_left": {"group": "editor", "label": "Scroll bar left", "keys": [], "code": SCROLL_LEFT_CODE},
	"editor_scroll_right": {"group": "editor", "label": "Scroll bar right", "keys": [], "code": SCROLL_RIGHT_CODE},
	"editor_scroll_up": {"group": "editor", "label": "Scroll bar up", "keys": [], "code": SCROLL_UP_CODE},
	"editor_scroll_down": {"group": "editor", "label": "Scroll bar down", "keys": [], "code": SCROLL_DOWN_CODE},
	"pointer_left": {"group": "pointer", "label": "Mouse left button", "keys": ["mouse:left"]},
	"pointer_right": {"group": "pointer", "label": "Mouse right button", "keys": ["mouse:right"]},
	"window_fullscreen": {"group": "window", "label": "Full screen / window", "keys": ["F11"]},
	"debug_free_camera": {"group": "debug", "label": "Free camera (debug)", "keys": ["F"], "code": 0x66},
	"debug_reset": {"group": "debug", "label": "Reset the car (debug)", "keys": ["Backspace"], "code": 0x08},
}
## add_action's pad names, by place, not label (face_bottom: Xbox A, PlayStation
## Cross, Nintendo B); Controllers.PAD maps them.
const PAD_BUTTONS := ["face_bottom", "face_right", "face_left", "face_top", "shoulder_left",
	"shoulder_right", "trigger_left", "trigger_right", "stick_left", "stick_right", "dpad_up", "dpad_down",
	"dpad_left", "dpad_right", "start", "select", "guide", "left_stick_up", "left_stick_down",
	"left_stick_left", "left_stick_right", "right_stick_up", "right_stick_down", "right_stick_left",
	"right_stick_right"]
const _MOUSE_NAMES := {"left": MOUSE_BUTTON_LEFT, "right": MOUSE_BUTTON_RIGHT, "middle": MOUSE_BUTTON_MIDDLE}

## A device's press outside the menus; keyboard keys reach the race as events.
signal device_pressed(action: String)

## Null: the default bindings, in memory.
var settings: GameSettings
## Null in a scripted launch.
var controllers: Controllers
var host: PluginHost
## Device presses go to the menus' key queue, not to the race.
var menus_on := false
## Looked up in order; the editor puts "editor" first, the replay panel
## "camera" and "replay".
var menu_groups := PackedStringArray(MENU_GROUPS)
## ReadLine: each key gives its own code and presses no action.
var text_entry := false
## With its modifiers, for a page that waits for a key to bind.
var last_key := 0
## plugin_bits at the last tick_input.
var tick_plugin_bits := 0
## Name -> {group, label, keys (defaults), code, bit, buttons_only, default,
## bound, read_in}.
var actions := {}
var order := PackedStringArray()
## Index = plugin bit; "" a bit freed by a switched-off plugin, so the others
## keep theirs.
var plugin_actions := PackedStringArray()
## Name -> {width, value, owner}; _tick_bits: "<name>#<bit>" -> [name, bit].
var _tick_values := {}
var _tick_bits := {}
## Tick value name -> its bits' slots in plugin_actions (-1 for none), cleared
## whenever a slot is given or freed.
var _slot_cache := {}
var _holds := {}
## Counts each added or removed action, for what is built from `order`.
var revision := 0
## Source -> the plugin acting when it first held something.
var _hold_owners := {}
## Source -> {"map": {action: target, "" none}, "owner"}.
var _routes := {}
## Player -> [label, owner].
var _player_labels := {}
var _was := {}
var _pressed := {}
var _released := {}
var _codes: Array[int] = []
var _pointer := Vector2.ZERO
var _updated := -1


func _init(game_settings: GameSettings = null) -> void:
	name = "InputRouter"
	process_priority = -999  # after InputScript (-1000), before the menus and the race
	settings = game_settings
	for action: String in ACTIONS:
		_add(action, ACTIONS[action])


## The spec's keys are in docs/plugins/input.md. A non-cosmetic action takes the
## next plugin bit; false, with a warning, for a taken or empty name.
func add_action(action: String, spec := {}) -> bool:
	if action.is_empty() or actions.has(action):
		push_warning("InputRouter: action %s %s; not added." % [action, "is already there" if not action.is_empty() else "has no name"])
		return false
	if not bool(spec.get("cosmetic", false)) and free_plugin_bits() < 1:
		push_warning("InputRouter: action %s: all %d plugin bits are taken; not added." % [action, PLUGIN_BITS])
		return false
	var entry := spec.duplicate()
	if not entry.has("group"):
		entry["group"] = "plugin"
	var pad := PackedStringArray()
	for button in entry.get("pad", []):
		if str(button) in PAD_BUTTONS:
			pad.append(str(button))
		else:
			push_warning("InputRouter: action %s: no controller button named %s." % [action, button])
	entry["pad"] = pad
	if entry.has("read_in"):
		var read_in := _contexts_of(action, entry)
		if read_in.is_empty():
			entry.erase("read_in")
		else:
			entry["read_in"] = read_in
	entry["owner"] = PluginHost.owner_or(str(spec.get("owner", "")))
	_add(action, entry)
	if not bool(spec.get("cosmetic", false)):
		var free := plugin_actions.find("")
		if free >= 0:
			plugin_actions[free] = action
		else:
			plugin_actions.append(action)
		_slot_cache.clear()
	return true


## The spec's valid read_in contexts, warning of the rest; empty for a mirror
## (read where its action is) or a value that is not a list.
func _contexts_of(action: String, entry: Dictionary) -> PackedStringArray:
	var read_in := PackedStringArray()
	if actions.has(str(entry.get("mirrors", ""))):
		push_warning("InputRouter: action %s: a mirror takes read_in from its action." % action)
		return read_in
	if not (entry["read_in"] is Array or entry["read_in"] is PackedStringArray):
		push_warning("InputRouter: action %s: read_in is not a list." % action)
		return read_in
	for context in entry["read_in"]:
		if CONTEXTS.has(str(context)):
			read_in.append(str(context))
		else:
			push_warning("InputRouter: action %s: no context named %s." % [action, context])
	return read_in


## Frees their bits, the others' kept; their saved keys stay for when the
## plugin comes back.
func remove_owner(owner: String) -> void:
	if owner.is_empty():
		return
	for action: String in actions.keys():
		if str(actions[action].get("owner", "")) != owner:
			continue
		actions.erase(action)
		order.remove_at(order.find(action))
		revision += 1
		var bit := plugin_actions.find(action)
		if bit >= 0:
			plugin_actions[bit] = ""
		for table: Dictionary in [_holds, _was, _pressed, _released]:
			table.erase(action)
	release_source(owner)
	for source: String in _hold_owners.keys():
		if _hold_owners[source] == owner:
			release_source(source)
	for value_name: String in _tick_values.keys():
		if str(_tick_values[value_name]["owner"]) == owner:
			remove_tick_value(value_name)
	for source: String in _routes.keys():
		if str(_routes[source]["owner"]) == owner:
			unroute_source(source)
	for player: int in _player_labels.keys():
		if str(_player_labels[player][1]) == owner:
			_player_labels.erase(player)
	_trim_plugin_actions()


## Names player `player`'s Controls page "<label> controls"; "" unnames it.
func set_player_label(player: int, label: String, owner := "") -> void:
	if label == "":
		_player_labels.erase(player)
	else:
		_player_labels[player] = [label, PluginHost.owner_or(owner)]


func player_label(player: int) -> String:
	return str(_player_labels[player][0]) if _player_labels.has(player) else ""


## The plugin that names player `player`'s page; "" for none.
func label_owner(player: int) -> String:
	return str(_player_labels[player][1]) if _player_labels.has(player) else ""


## `source` (such as "joy1") gives map's target ("" none) in place of each
## action; replaces its route and lets go what it held.
func route_source(source: String, map: Dictionary, owner := "") -> void:
	release_source(source)
	_routes[source] = {"map": map.duplicate(), "owner": PluginHost.owner_or(owner)}


func unroute_source(source: String) -> void:
	if _routes.erase(source):
		release_source(source)


## The plugin that routes `source`; "" for none.
func route_owner(source: String) -> String:
	return str(_routes[source]["owner"]) if _routes.has(source) else ""


## The action a mirror copies, else itself: its group says where it is read.
func _context_action(action: String) -> String:
	var of := str(actions[action].get("mirrors", ""))
	return of if actions.has(of) else action


## False for an action that only controller buttons can bind.
func takes_keys(action: String) -> bool:
	return actions.has(action) and not actions[action].get("buttons_only", false)


func is_mirror(action: String) -> bool:
	return actions.has(action) and str(actions[action].get("mirrors", "")) != ""


## Through `source`'s route: "" for none, itself without a route.
func routed_action(source: String, action: String) -> String:
	if source == "" or not _routes.has(source):
		return action
	var map: Dictionary = _routes[source]["map"]
	return str(map[action]) if map.has(action) else action


func free_plugin_bits() -> int:
	return plugin_actions.count("") + PLUGIN_BITS - plugin_actions.size()


func _trim_plugin_actions() -> void:
	while not plugin_actions.is_empty() and plugin_actions[-1] == "":
		plugin_actions.remove_at(plugin_actions.size() - 1)
	_slot_cache.clear()


## `width` 1 to 32 unsigned bits from the free plugin bits, recorded as actions'
## are. False, with a warning, for a taken or empty name or a bad width.
func add_tick_value(value_name: String, width: int, owner := "") -> bool:
	if value_name.is_empty() or _tick_values.has(value_name) or width < 1 or width > 32:
		push_warning("InputRouter: tick value %s (%d bits) not added: %s." % [value_name, width, "a bad width" if value_name != "" and not _tick_values.has(value_name) else "a name taken or empty"])
		return false
	if free_plugin_bits() < width:
		push_warning("InputRouter: tick value %s (%d bits) not added: only %d of the %d plugin bits are free." % [value_name, width, free_plugin_bits(), PLUGIN_BITS])
		return false
	_tick_values[value_name] = {"width": width, "value": 0, "owner": PluginHost.owner_or(owner)}
	for i in width:
		var bit_name := "%s#%d" % [value_name, i]
		_tick_bits[bit_name] = [value_name, i]
		var free := plugin_actions.find("")
		if free >= 0:
			plugin_actions[free] = bit_name
		else:
			plugin_actions.append(bit_name)
	_slot_cache.clear()
	return true


func remove_tick_value(value_name: String) -> void:
	if not _tick_values.has(value_name):
		return
	for i in int(_tick_values[value_name]["width"]):
		var bit_name := "%s#%d" % [value_name, i]
		_tick_bits.erase(bit_name)
		var bit := plugin_actions.find(bit_name)
		if bit >= 0:
			plugin_actions[bit] = ""
	_tick_values.erase(value_name)
	_trim_plugin_actions()


## The plugin that added tick value `value_name`; "" for none.
func tick_value_owner(value_name: String) -> String:
	return str(_tick_values[value_name]["owner"]) if _tick_values.has(value_name) else ""


## Tick value `value_name`'s width in bits; 0 for none.
func tick_value_width(value_name: String) -> int:
	return int(_tick_values[value_name]["width"]) if _tick_values.has(value_name) else 0


## Masked to its width; for the ticks from now on.
func set_tick_value(value_name: String, value: int) -> void:
	if _tick_values.has(value_name):
		_tick_values[value_name]["value"] = value & ((1 << int(_tick_values[value_name]["width"])) - 1)


## From a tick's Race.plugin_bits (a replay's mapped to this launch's order).
func tick_value(value_name: String, width: int, bits: int) -> int:
	var slots := _value_slots(value_name, width)
	var v := 0
	for i in width:
		var bit := slots[i]
		if bit >= 0 and bit < PLUGIN_BITS and bits & (1 << bit) != 0:
			v |= 1 << i
	return v


func _value_slots(value_name: String, width: int) -> PackedInt32Array:
	var slots: PackedInt32Array = _slot_cache.get(value_name, PackedInt32Array())
	if slots.size() != width:
		slots.resize(width)
		for i in width:
			slots[i] = plugin_actions.find("%s#%d" % [value_name, i])
		_slot_cache[value_name] = slots
	return slots


## None for core actions: their controller bindings are in controllers.json.
func pad_defaults(action: String) -> PackedStringArray:
	return actions[action].get("pad", PackedStringArray()) if actions.has(action) else PackedStringArray()


func has_action(action: String) -> bool:
	return actions.has(action)


func actions_in(group: String) -> PackedStringArray:
	var out := PackedStringArray()
	for action in order:
		if actions[action]["group"] == group:
			out.append(action)
	return out


## Read at the same time somewhere (CONTEXTS, narrowed by read_in); a mirror
## is read where its action is.
func share_context(a: String, b: String) -> bool:
	if not actions.has(a) or not actions.has(b):
		return false
	for context: String in CONTEXTS:
		if _read_in(a, context) and _read_in(b, context):
			return true
	return false


func _read_in(action: String, context: String) -> bool:
	var entry: Dictionary = actions[_context_action(action)]
	if entry.has("read_in") and not context in (entry["read_in"] as PackedStringArray):
		return false
	return entry["group"] in CONTEXTS[context]


func label(action: String) -> String:
	return str(actions[action].get("label", action)) if actions.has(action) else action


func bindings(action: String) -> PackedStringArray:
	var out := PackedStringArray()
	if actions.has(action):
		for b: int in actions[action]["bound"]:
			out.append(binding_name(b))
	return out


## Names that are not keys are left out; saved.
func bind(action: String, keys: PackedStringArray) -> void:
	if not actions.has(action):
		return
	var parsed: Array[int] = []
	var names := PackedStringArray()
	for k in keys:
		var b := parse_binding(k)
		if b != 0 and not b in parsed:
			parsed.append(b)
			names.append(binding_name(b))
	actions[action]["bound"] = parsed
	if settings != null:
		settings.set_input_bindings(action, names)


func reset(action: String) -> void:
	if not actions.has(action):
		return
	actions[action]["bound"] = (actions[action]["default"] as Array[int]).duplicate()
	if settings != null:
		settings.set_input_bindings(action, null)


func held(action: String) -> bool:
	if not actions.has(action):
		return false
	if not (_holds.get(action, {}) as Dictionary).is_empty():
		return true
	for b: int in actions[action]["bound"]:
		if _binding_held(b):
			return true
	return false


func just_pressed(action: String) -> bool:
	return _pressed.has(action)


func just_released(action: String) -> bool:
	return _released.has(action)


## A hold, not a press (press_first); `owner` lets go of it at switch-off.
func set_held(action: String, source: String, on: bool, owner := "") -> void:
	action = routed_action(source, action)
	if not actions.has(action):
		return
	var by: Dictionary = _holds.get(action, {})
	if on:
		by[source] = true
		_holds[action] = by
		owner = PluginHost.owner_or(owner)
		if owner != "" and not _hold_owners.has(source):
			_hold_owners[source] = owner
	else:
		by.erase(source)


func release_source(source: String) -> void:
	for action in _holds:
		(_holds[action] as Dictionary).erase(source)
	_hold_owners.erase(source)


func press(action: String) -> void:
	press_first(PackedStringArray([action]))


## In the menus one code, the first pressable action's by menu_groups' order;
## in the race device_pressed for each.
func press_first(bound: PackedStringArray, source := "") -> void:
	if _routes.has(source):
		var routed := PackedStringArray()
		for action in bound:
			var to := routed_action(source, action)
			if to != "" and not to in routed:
				routed.append(to)
		bound = routed
	if menus_on:
		for group in _menu_lookup():
			for action in bound:
				var entry: Dictionary = actions.get(action, {})
				if not entry.is_empty() and entry["group"] == group and int(entry.get("code", 0)) != 0:
					_codes.append(int(entry["code"]))
					return
		return
	for action in bound:
		if actions.has(action):
			device_pressed.emit(action)


func _menu_lookup() -> PackedStringArray:
	var groups := menu_groups.duplicate()
	groups.append("plugin")
	return groups


## `by` in original pixels.
func move_pointer(by: Vector2) -> void:
	_pointer += by


## Whole pixels moved since the last call.
func take_pointer_motion() -> Vector2i:
	var whole := Vector2i(int(_pointer.x), int(_pointer.y))
	_pointer -= Vector2(whole)
	return whole


## As mouse_get_state: bit 0 left, bit 1 right.
func pointer_buttons() -> int:
	return (1 if held("pointer_left") else 0) | (2 if held("pointer_right") else 0)


func pointer_pressed(event: InputEventMouseButton) -> bool:
	if not event.pressed:
		return false
	for action in ["pointer_left", "pointer_right"]:
		if -int(event.button_index) in (actions[action]["bound"] as Array):
			return true
	return false


func take_codes() -> Array[int]:
	var out := _codes
	_codes = []
	return out


## A key's own BIOS code unless a menu action binds it; a moved core default
## key gives 0.
func menu_code(event: InputEventKey) -> int:
	var raw := bios_code(event)
	var b := event_binding(event)
	if event.pressed and not event.echo:
		last_key = b
	if text_entry:
		return raw
	var found := _lookup(b, _menu_lookup())
	if found == "":
		return raw
	if found == "-":
		return 0
	# a core action's default key gives the original's code
	if actions[found]["group"] != "plugin" and _hits(b, actions[found]["default"]):
		return raw
	return int(actions[found]["code"])


func key_action(event: InputEventKey, groups := RACE_GROUPS) -> String:
	var b := event_binding(event)
	var found := _lookup(b, PackedStringArray(groups))
	if found == "-":
		return ""
	if found != "" and actions[found]["group"] != "plugin" and not b in actions[found]["bound"]:
		# a rebound key keeps its modifiers' old behaviour
		if not _hits(b, actions[found]["default"]):
			return found
		return found if _race_code_matches(event, found) else ""
	return found


## A modified key matches a core race action only by the original's BIOS code
## (handle_ingame_kb_shortcuts): Esc stays 1Bh, Shift+C is 'C', Ctrl+C is not.
func _race_code_matches(event: InputEventKey, action: String) -> bool:
	var code := bios_code(event)
	if event.keycode != KEY_ESCAPE and (event.ctrl_pressed or event.alt_pressed):
		code = -1  # a control character or a scan code alone: none in its table
	var want := int(actions[action]["code"])
	# its table holds 'C' and 'D' beside 'c' and 'd', but no 'T'
	return code == want or (action in ["camera_cycle", "camera_dashboard"] and code == want - 0x20)


## Every held race action's bit, as get_kb_or_joy_flags ORs every key down.
func race_input() -> int:
	var input := 0
	for action: String in ACTIONS:
		if ACTIONS[action].has("bit") and held(action):
			input |= int(ACTIONS[action]["bit"])
	return input


## A filter that changes the byte marks the launch as sim-plugged
## (input_changed).
func tick_input(input: int, race: Race) -> int:
	tick_plugin_bits = plugin_bits()
	if host != null and host.joined("race_input"):
		var out := host.filter_race_input(input, race, tick_plugin_bits) & 0xFF
		if out != input:
			host.input_changed = true
		input = out
	return input


func plugin_bits() -> int:
	var bits := 0
	for i in mini(plugin_actions.size(), PLUGIN_BITS):
		var tick_bit: Array = _tick_bits.get(plugin_actions[i], [])
		if not tick_bit.is_empty():
			if int(_tick_values[tick_bit[0]]["value"]) & (1 << int(tick_bit[1])) != 0:
				bits |= 1 << i
		elif held(plugin_actions[i]):
			bits |= 1 << i
	return bits


## -1 for an action without a bit.
func plugin_bit(action: String) -> int:
	return plugin_actions.find(action)


func _process(delta: float) -> void:
	update(delta)


## Once a frame, from MenuScreen.frame or _process, before the race reads input.
func update(delta: float) -> void:
	var frame := Engine.get_process_frames()
	if frame == _updated:
		return
	_updated = frame
	if controllers != null:
		controllers.frame(delta)
	if host != null:
		host.input_frame(delta)
	_pressed.clear()
	_released.clear()
	for action in order:
		var on := held(action)
		if on != bool(_was.get(action, false)):
			_was[action] = on
			if text_entry:
				continue  # keys typed into a text box press no action
			if on:
				_pressed[action] = true
			else:
				_released[action] = true
	if host != null:
		for action in _pressed:
			host.call_hook("action_pressed", [action])
		for action in _released:
			host.call_hook("action_released", [action])


## A key event as a binding: its keycode with its modifiers.
static func event_binding(event: InputEventKey) -> int:
	return event.keycode | (event.get_modifiers_mask() & MODIFIERS)


## A key is positive, "mouse:<button>" the button's negative, 0 neither.
static func parse_binding(text: String) -> int:
	if text.begins_with("mouse:"):
		return -int(_MOUSE_NAMES.get(text.substr(6), 0))
	var key := OS.find_keycode_from_string(text)
	return int(key) if (int(key) & KEY_CODE_MASK) != 0 else 0


static func binding_name(b: int) -> String:
	if b < 0:
		for n: String in _MOUSE_NAMES:
			if _MOUSE_NAMES[n] == -b:
				return "mouse:" + n
		return ""
	return OS.get_keycode_string(b as Key)


## kb_get_char: ASCII, or the scan code << 8.
static func bios_code(event: InputEventKey) -> int:
	# F1-F10: scan codes 3Bh-44h, with Shift 54h-5Dh (the editor's categories)
	if event.keycode >= KEY_F1 and event.keycode <= KEY_F10:
		var n: int = event.keycode - KEY_F1
		return (0x54 + n) << 8 if event.shift_pressed else (0x3B + n) << 8
	match event.keycode:
		KEY_ENTER, KEY_KP_ENTER:
			return 0x0D
		KEY_ESCAPE:
			return 0x1B
		KEY_UP:
			return 0x4800
		KEY_DOWN:
			return 0x5000
		KEY_LEFT:
			return 0x4B00
		KEY_RIGHT:
			return 0x4D00
		KEY_HOME:
			return 0x4700
		KEY_END:
			return 0x4F00
		KEY_INSERT:
			return 0x5200
		KEY_DELETE:
			return 0x5300
		KEY_BACKSPACE:
			return 0x08
		KEY_TAB:
			return 0x09
	if event.unicode > 0 and event.unicode < 128:
		return event.unicode
	return 0


func _add(action: String, spec: Dictionary) -> void:
	var entry := spec.duplicate()
	var defaults: Array[int] = []
	for k in entry.get("keys", []):
		var b := parse_binding(str(k))
		if b != 0:
			defaults.append(b)
		else:
			push_warning("InputRouter: action %s: no key named %s." % [action, k])
	entry["default"] = defaults
	var bound := defaults.duplicate()
	var saved: Variant = settings.input_bindings(action) if settings != null else null
	if saved is Array or saved is PackedStringArray:
		bound = []
		for k in saved:
			var b := parse_binding(str(k))
			if b != 0:
				bound.append(b)
	entry["bound"] = bound
	actions[action] = entry
	order.append(action)
	revision += 1


## "-" when a core action had `b` as a default but no longer binds it (the key
## gives nothing); "" for none.
func _lookup(b: int, groups: PackedStringArray) -> String:
	for group in groups:
		var moved := false
		for exact in [true, false]:
			for action in order:
				var entry: Dictionary = actions[action]
				if entry["group"] != group or int(entry.get("code", 0)) == 0:
					continue
				var bound: Array = entry["bound"]
				if (exact and b in bound) or (not exact and (b & KEY_CODE_MASK) in bound):
					return action
				if exact and group != "plugin" and _hits(b, entry["default"]):
					moved = true
		if moved:
			return "-"
	return ""


## The same, or the key without modifiers.
static func _hits(b: int, list: Array) -> bool:
	return b in list or (b & KEY_CODE_MASK) in list


static func _binding_held(b: int) -> bool:
	if b < 0:
		return Input.is_mouse_button_pressed(-b as MouseButton)
	if not Input.is_key_pressed((b & KEY_CODE_MASK) as Key):
		return false
	if b & KEY_MASK_SHIFT and not Input.is_key_pressed(KEY_SHIFT):
		return false
	if b & KEY_MASK_CTRL and not Input.is_key_pressed(KEY_CTRL):
		return false
	if b & KEY_MASK_ALT and not Input.is_key_pressed(KEY_ALT):
		return false
	if b & KEY_MASK_META and not Input.is_key_pressed(KEY_META):
		return false
	return true
