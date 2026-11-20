class_name InputRouter
extends Node
## Every input of the game as named actions (not in the original, which reads the keyboard, the
## mouse and the joystick directly): Game makes one (Game.input) before the screen and the plugins,
## gives it to MenuScreen and each TrackView; a TrackView launched on its own makes its own. No flags
## or env vars. With the keyboard and mouse alone (no plugin feeding it), the menus' key codes, the
## mouse buttons and the race's per-tick input byte are exactly what the original's keyboard gives.
##
## Actions (ACTIONS, then add_action's): name -> group, label, the keys bound by default (Godot key
## names as OS.get_keycode_string writes them, such as "Up", "Kp Enter", "Shift+F1", or
## "mouse:left" / "mouse:right" / "mouse:middle"), and either a code (a pressable action: the BIOS
## key code the menus get, or a code past BIOS_END for one the original has no key for) or none (a
## held action: the race's input bits, Ctrl in the replay panel, the mouse buttons, plugin actions).
## The race's held actions carry their input byte bit. A plugin's action with a code is pressable in
## the menus after the menu_groups (group "plugin" looked up last); every action add_action adds, in
## any group, has a per-tick bit (plugin_bit) unless it is cosmetic, and may name default controller buttons (pad,
## PAD_BUTTONS, pad_defaults) for the game controllers (Controllers) to bind, and the action it is
## another player's copy of ("mirrors": a second player's, whose Controls page shows it as that action).
## Groups: race (the input byte and Esc), camera (c, d, t, F1-F4, in the race and the replay panel),
## replay (the replay panel's r, + and -, Ctrl), menu (the menus' keys), editor (the track editor's),
## pointer (the mouse buttons), window (full screen / window, held: Game toggles on its press,
## read everywhere), debug (debug exports: the free camera, the car reset), plugin.
## Keyboard bindings: each action's keys, the defaults unless user://settings.cfg's [input] has the
## action (GameSettings.input_bindings): bind() sets and saves them, reset() goes back to the
## defaults. A key matches a binding with the same modifiers first, else one without modifiers.
## Menus (menu_code, MenuScreen._input): a key gives its own BIOS code (bios_code) as the original's
## keyboard buffer does, unless a pressable action of the menu_groups (in their order, then "plugin")
## binds it: then its own code when it is one of a core action's default keys, else the action's
## code; a default key of a core group's pressable action that the action no longer binds gives
## nothing (it was moved). While
## text_entry (ReadLine) every key gives its own code. With the default bindings every key gives its
## own code. A screen that sets menu_groups (the track editor, the replay panel) has its dialogs
## (Dialog, FileSelect) look up MENU_GROUPS alone, so a key moved off an editor action works there.
## Devices (Controllers, plugins): set_held(action, source, on) holds an action for a
## source; press_first(actions) is a button's press (and each repeat) for the actions it is bound
## to: while the menus are up (menus_on) the code of the first pressable one of the first of the
## menu_groups goes into the menus' key queue (take_codes), as one key gives one code; otherwise
## device_pressed goes to the race (TrackView) for each. move_pointer moves the menus' pointer.
## Each frame (update: from MenuScreen.frame as the menus resume, which is before any _process, else
## from _process, before the race reads its input; once a frame) the input_frame hook runs, then the
## actions held now are compared with the last frame's: just_pressed / just_released and the
## action_pressed / action_released hooks.
## The race (TrackView): race_input() is the input byte held now (accelerate before brake, left before
## right, as the original); tick_input() passes it through the race_input FILTER hook for each tick
## and keeps the plugin actions held then (tick_plugin_bits, a bit per plugin action in the order
## added, cosmetic ones left out: plugin_bit), which the race takes for the tick (Race.plugin_bits) and
## a replay's sidecar records beside the .RPL. The .RPL keeps one byte per tick.
## Tick values (add_tick_value: a number a device gives, such as a stick's position): `width` of the
## plugin bits, named "<name>#<bit>" (low bit first) in plugin_actions as an action's bit is, so a
## replay's sidecar records and maps them by name; set_tick_value sets the number each frame (no
## action, nothing on the Controls pages), tick_value reads it back from a tick's bits.
## A filter that changes a tick's byte makes the launch count as one with a sim plugin
## (PluginHost.input_changed, any_sim_plugin_on).
## Source routes (route_source: say, a second player on a controller of their own): what a
## source (a device, "joy1") holds or presses goes to other actions in its place (race_accelerate to
## a plugin's), or nowhere for an action routed to "".

## BIOS codes end here; codes from BIOS_END on are the router's own (actions with no key in the
## original, such as the track editor's scroll bar steps).
const BIOS_END := 0x10000
## The per-tick plugin bits (plugin_bits): non-cosmetic actions and tick values' bits, all plugins'.
const PLUGIN_BITS := 63
const SCROLL_LEFT_CODE := BIOS_END
const SCROLL_RIGHT_CODE := BIOS_END + 1
const SCROLL_UP_CODE := BIOS_END + 2
const SCROLL_DOWN_CODE := BIOS_END + 3
## The modifiers a binding can have.
const MODIFIERS := KEY_MASK_SHIFT | KEY_MASK_CTRL | KEY_MASK_ALT | KEY_MASK_META
const GROUPS := ["race", "camera", "replay", "menu", "editor", "pointer", "window", "debug", "plugin"]
## The groups whose pressable actions the race takes keys for.
const RACE_GROUPS := ["race", "camera", "debug"]
## The menus' own groups (menu_groups at the start, and in dialogs).
const MENU_GROUPS := ["menu"]
## The groups read at the same time, by where (the Controls pages warn of a key bound twice within
## one): the race, the replay panel (its menu_groups), the menus, the track editor (its own keys
## before the menus', which share theirs with it on purpose); plugin actions everywhere.
const CONTEXTS := {
	"race": ["race", "camera", "debug", "window", "plugin"],
	"replay panel": ["camera", "replay", "menu", "window", "plugin"],
	"menus": ["menu", "window", "plugin"],
	"track editor": ["editor", "window", "plugin"],
}
const ACTIONS := {
	"race_accelerate": {"group": "race", "label": "Accelerate", "keys": ["Up"], "bit": 0x01},
	"race_brake": {"group": "race", "label": "Brake", "keys": ["Down"], "bit": 0x02},
	"race_left": {"group": "race", "label": "Steer left", "keys": ["Left"], "bit": 0x08},
	"race_right": {"group": "race", "label": "Steer right", "keys": ["Right"], "bit": 0x04},
	"race_shift_up": {"group": "race", "label": "Shift up", "keys": ["Space"], "bit": 0x10},
	"race_shift_down": {"group": "race", "label": "Shift down", "keys": ["Enter", "Kp Enter"], "bit": 0x20},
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
## A plugin action's default controller buttons (add_action's pad) by place, not by any controller's
## labels: the four face buttons (bottom: Xbox A, PlayStation Cross, Nintendo B), the shoulders and
## triggers, the sticks pressed and pushed, the d-pad, start, select (back, share) and guide. The
## game controllers (Controllers.PAD) turn them into their own bindings.
const PAD_BUTTONS := ["face_bottom", "face_right", "face_left", "face_top", "shoulder_left",
	"shoulder_right", "trigger_left", "trigger_right", "stick_left", "stick_right", "dpad_up", "dpad_down",
	"dpad_left", "dpad_right", "start", "select", "guide", "left_stick_up", "left_stick_down",
	"left_stick_left", "left_stick_right", "right_stick_up", "right_stick_down", "right_stick_left",
	"right_stick_right"]
## The race's held actions in the order race_input reads them: [action, the one it excludes].
const _RACE_PAIRS := [["race_accelerate", "race_brake"], ["race_left", "race_right"]]
const _MOUSE_NAMES := {"left": MOUSE_BUTTON_LEFT, "right": MOUSE_BUTTON_RIGHT, "middle": MOUSE_BUTTON_MIDDLE}

## A pressable action pressed by a device (not the keyboard, whose keys reach the race as events)
## while the menus are not up.
signal device_pressed(action: String)

## Where the keyboard bindings are kept; null: the defaults, in memory.
var settings: GameSettings
## The game controllers (Game.controllers), read each frame before the input_frame hook; null in a
## scripted launch.
var controllers: Controllers
## The plugins (their hooks); null: none.
var host: PluginHost
## The menus are up (Game._show_menus): device presses go to their key queue, not to the race.
var menus_on := false
## The groups whose pressable actions the menus' keys look up, in order (MenuScreen; the track editor
## puts "editor" first, the replay panel "camera" and "replay").
var menu_groups := PackedStringArray(["menu"])
## A text field takes the keys (ReadLine): each key gives its own code.
var text_entry := false
## The last key pressed in the menus, with its modifiers (for a page that waits for a key to bind).
var last_key := 0
## The plugin actions held at the last tick_input (a bit per plugin action, plugin_bit).
var tick_plugin_bits := 0
## Every action: name -> {group, label, keys (defaults), code, bit, default (parsed), bound (parsed)}.
var actions := {}
## The actions in the order they were added.
var order := PackedStringArray()
## The plugin actions in the order added: their bits ("" a bit free again: its action's plugin was
## switched off, so the others keep theirs; a later add_action takes it).
var plugin_actions := PackedStringArray()
## Tick value name -> {width, value, owner} (add_tick_value); "<name>#<bit>" -> [name, bit].
var _tick_values := {}
var _tick_bits := {}
## Action -> {source: true} while a device holds it.
var _holds := {}
## Source -> {"map": {action: the action it goes to, "" none}, "owner"} (route_source).
var _routes := {}
## Player -> [label, owner]: the players' names on the Controls pages (set_player_label).
var _player_labels := {}
var _was := {}
var _pressed := {}
var _released := {}
var _codes: Array[int] = []
var _pointer := Vector2.ZERO
## The process frame update ran last (once a frame).
var _updated := -1


func _init(game_settings: GameSettings = null) -> void:
	name = "InputRouter"
	process_priority = -999  # after InputScript (-1000), before the menus and the race
	settings = game_settings
	for action: String in ACTIONS:
		_add(action, ACTIONS[action])


## A plugin's action `action` (best "<plugin id>.<name>"): spec {label, keys (default keys, may be
## empty), group (default "plugin"), code (a BIOS code or one from BIOS_END on: a pressable action,
## its code going to the menus; in group "plugin" looked up after the menu_groups), cosmetic (true:
## it changes nothing in the race, such as a horn: no per-tick bit, never recorded), pad (default
## controller buttons, PAD_BUTTONS' names such as "face_top": what the game controllers bind the
## action to until the user remaps it), owner (its plugin; default the one whose code runs,
## PluginHost.acting)}. Its keys are the saved ones when settings.cfg has them; any
## other than a cosmetic one gets the next per-tick bit (plugin_bit) whatever its group, which a
## replay's sidecar records. False, with a warning, when the name is taken or empty; a pad name not in
## PAD_BUTTONS warns and is left out.
func add_action(action: String, spec := {}) -> bool:
	if action.is_empty() or actions.has(action):
		push_warning("InputRouter: action %s %s; not added." % [action, "is already there" if not action.is_empty() else "has no name"])
		return false
	if not bool(spec.get("cosmetic", false)) and _free_plugin_bits() < 1:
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
	entry["owner"] = PluginHost.owner_or(str(spec.get("owner", "")))
	_add(action, entry)
	if not bool(spec.get("cosmetic", false)):
		var free := plugin_actions.find("")
		if free >= 0:
			plugin_actions[free] = action
		else:
			plugin_actions.append(action)
	return true


## The actions plugin `owner` added gone (switched off, PluginHost.switch), with what holds them; their
## bits free (plugin_actions), the other actions' bits as they were. Their saved keys stay in
## settings.cfg for when it comes back.
func remove_owner(owner: String) -> void:
	if owner.is_empty():
		return
	for action: String in actions.keys():
		if str(actions[action].get("owner", "")) != owner:
			continue
		actions.erase(action)
		order.remove_at(order.find(action))
		var bit := plugin_actions.find(action)
		if bit >= 0:
			plugin_actions[bit] = ""
		for table: Dictionary in [_holds, _was, _pressed, _released]:
			table.erase(action)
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


## Player `player` (1 the player's own actions) named `label` on the Controls pages (its page's title
## "<label> controls", its actions in clash boxes "<label>: ..."), for plugin `owner`; "" not named again.
func set_player_label(player: int, label: String, owner := "") -> void:
	if label == "":
		_player_labels.erase(player)
	else:
		_player_labels[player] = [label, PluginHost.owner_or(owner)]


## Player `player`'s name (set_player_label), "" without.
func player_label(player: int) -> String:
	return str(_player_labels[player][0]) if _player_labels.has(player) else ""


## What `source` (a device, such as "joy1") holds and presses of the actions in `map` goes to the
## action each names instead ("" to none), for plugin `owner`; another route of the source is replaced.
## What the source held is let go.
func route_source(source: String, map: Dictionary, owner := "") -> void:
	release_source(source)
	_routes[source] = {"map": map.duplicate(), "owner": PluginHost.owner_or(owner)}


## `source`'s route gone (route_source), what it held let go.
func unroute_source(source: String) -> void:
	if _routes.erase(source):
		release_source(source)


## Some action is another player's copy of one (add_action's "mirrors"): the Controls pages then
## name the player's own page Player 1 controls and leave the copies to theirs.
func has_mirrors() -> bool:
	for action: String in order:
		if is_mirror(action):
			return true
	return false


## The action whose group says where `action` is read: the one it is a copy of, else itself.
func _context_action(action: String) -> String:
	var of := str(actions[action].get("mirrors", ""))
	return of if actions.has(of) else action


## `action` is another player's copy of one (add_action's "mirrors").
func is_mirror(action: String) -> bool:
	return actions.has(action) and str(actions[action].get("mirrors", "")) != ""


## `action` as `source` gives it (its route's, "" for none; itself without a route): a controller
## plugin leaves a stick whose race_right goes elsewhere out of the player's steering.
func routed_action(source: String, action: String) -> String:
	if source == "" or not _routes.has(source):
		return action
	var map: Dictionary = _routes[source]["map"]
	return str(map[action]) if map.has(action) else action


## The plugin bits not taken by an action or a tick value.
func _free_plugin_bits() -> int:
	return plugin_actions.count("") + PLUGIN_BITS - plugin_actions.size()


func _trim_plugin_actions() -> void:
	while not plugin_actions.is_empty() and plugin_actions[-1] == "":
		plugin_actions.remove_at(plugin_actions.size() - 1)


## A tick value `value_name` (best "<plugin id>.<name>") of `width` bits (1 to 32; an unsigned number,
## 0 until set_tick_value), for `owner` (default the plugin whose code runs, PluginHost.acting); its
## bits are the next free plugin bits, recorded as the plugin actions' are. False, with a warning,
## when the name is taken or empty, or the width is out of range.
func add_tick_value(value_name: String, width: int, owner := "") -> bool:
	if value_name.is_empty() or _tick_values.has(value_name) or width < 1 or width > 32:
		push_warning("InputRouter: tick value %s (%d bits) not added: %s." % [value_name, width, "a bad width" if value_name != "" and not _tick_values.has(value_name) else "a name taken or empty"])
		return false
	if _free_plugin_bits() < width:
		push_warning("InputRouter: tick value %s (%d bits) not added: only %d of the %d plugin bits are free." % [value_name, width, _free_plugin_bits(), PLUGIN_BITS])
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
	return true


## Tick value `value_name` gone, its bits free (the others' kept).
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


func has_tick_value(value_name: String) -> bool:
	return _tick_values.has(value_name)


## Tick value `value_name` set to `value` (masked to its width) for the ticks from now on.
func set_tick_value(value_name: String, value: int) -> void:
	if _tick_values.has(value_name):
		_tick_values[value_name]["value"] = value & ((1 << int(_tick_values[value_name]["width"])) - 1)


## Tick value `value_name` (`width` bits) in a tick's plugin bits (Race.plugin_bits: this launch's
## bit order, a replay's mapped to it); 0 for a bit not there.
func tick_value(value_name: String, width: int, bits: int) -> int:
	var v := 0
	for i in width:
		var bit := plugin_actions.find("%s#%d" % [value_name, i])
		if bit >= 0 and bit < PLUGIN_BITS and bits & (1 << bit) != 0:
			v |= 1 << i
	return v


## The default controller buttons of `action` (add_action's pad, PAD_BUTTONS' names); none for the
## core's actions, whose controller bindings are Controllers' own (controllers.json).
func pad_defaults(action: String) -> PackedStringArray:
	return actions[action].get("pad", PackedStringArray()) if actions.has(action) else PackedStringArray()


func has_action(action: String) -> bool:
	return actions.has(action)


## The actions of `group` in order.
func actions_in(group: String) -> PackedStringArray:
	var out := PackedStringArray()
	for action in order:
		if actions[action]["group"] == group:
			out.append(action)
	return out


## Actions `a` and `b` are read at the same time somewhere (CONTEXTS), so one key should not be both.
## Another player's copy of an action (add_action's "mirrors") is read where that action is.
func share_context(a: String, b: String) -> bool:
	if not actions.has(a) or not actions.has(b):
		return false
	var ga: String = actions[_context_action(a)]["group"]
	var gb: String = actions[_context_action(b)]["group"]
	for groups: Array in CONTEXTS.values():
		if ga in groups and gb in groups:
			return true
	return false


func label(action: String) -> String:
	return str(actions[action].get("label", action)) if actions.has(action) else action


## The action's keyboard and mouse bindings as names ("Up", "Shift+F1", "mouse:left").
func bindings(action: String) -> PackedStringArray:
	var out := PackedStringArray()
	if actions.has(action):
		for b: int in actions[action]["bound"]:
			out.append(binding_name(b))
	return out


## The action's keyboard and mouse bindings set to `keys` (names as bindings gives them; those that
## are not keys are left out) and saved.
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


## The action's default bindings again (the saved ones forgotten).
func reset(action: String) -> void:
	if not actions.has(action):
		return
	actions[action]["bound"] = (actions[action]["default"] as Array[int]).duplicate()
	if settings != null:
		settings.set_input_bindings(action, null)


## The action is held now: one of its keys or mouse buttons, or a device.
func held(action: String) -> bool:
	if not actions.has(action):
		return false
	if not (_holds.get(action, {}) as Dictionary).is_empty():
		return true
	for b: int in actions[action]["bound"]:
		if _binding_held(b):
			return true
	return false


## The action came down this frame (since the last _process).
func just_pressed(action: String) -> bool:
	return _pressed.has(action)


func just_released(action: String) -> bool:
	return _released.has(action)


## `source` (a device's name, such as "joy0") holds `action` or lets it go (a hold, not a press:
## press_first).
func set_held(action: String, source: String, on: bool) -> void:
	action = routed_action(source, action)
	if not actions.has(action):
		return
	var by: Dictionary = _holds.get(action, {})
	if on:
		by[source] = true
		_holds[action] = by
	else:
		by.erase(source)


## Everything `source` holds let go (a device gone).
func release_source(source: String) -> void:
	for action in _holds:
		(_holds[action] as Dictionary).erase(source)


## A device's press of `action` (press_first of it alone).
func press(action: String) -> void:
	press_first(PackedStringArray([action]))


## A device button's press for the actions it is bound to: in the menus the code of the first
## pressable one, by the menu_groups' order, into their key queue; in the race device_pressed for each.
## With the device's `source` its route (route_source) applies.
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


## The menus' groups to look up: menu_groups, then "plugin".
func _menu_lookup() -> PackedStringArray:
	var groups := menu_groups.duplicate()
	groups.append("plugin")
	return groups


## The menus' mouse pointer moved by `by` original pixels (a device's).
func move_pointer(by: Vector2) -> void:
	_pointer += by


## The pointer's whole pixels moved since the last call (MenuScreen.input_checking).
func take_pointer_motion() -> Vector2i:
	var whole := Vector2i(int(_pointer.x), int(_pointer.y))
	_pointer -= Vector2(whole)
	return whole


## The mouse buttons as mouse_get_state gives them: bit 0 left, bit 1 right.
func pointer_buttons() -> int:
	return (1 if held("pointer_left") else 0) | (2 if held("pointer_right") else 0)


## Mouse button event `event` is a press of pointer_left or pointer_right (their bound buttons).
func pointer_pressed(event: InputEventMouseButton) -> bool:
	if not event.pressed:
		return false
	for action in ["pointer_left", "pointer_right"]:
		if -int(event.button_index) in (actions[action]["bound"] as Array):
			return true
	return false


## The codes devices pressed for the menus, taken.
func take_codes() -> Array[int]:
	var out := _codes
	_codes = []
	return out


## The menus' code for key event `event` (see the header): its own BIOS code with the default
## bindings.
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
	# a core action's default key gives its own code (the original's); a plugin's action its code
	if actions[found]["group"] != "plugin" and _hits(b, actions[found]["default"]):
		return raw
	return int(actions[found]["code"])


## The race's pressable action of key event `event` (RACE_GROUPS), "" for another key.
func key_action(event: InputEventKey, groups := RACE_GROUPS) -> String:
	var found := _lookup(event_binding(event), PackedStringArray(groups))
	return "" if found == "-" else found


## The race's input byte held now: accelerate, else brake; left, else right; 0x10 and 0x20.
func race_input() -> int:
	var input := 0
	for pair: Array in _RACE_PAIRS:
		if held(pair[0]):
			input |= int(actions[pair[0]]["bit"])
		elif held(pair[1]):
			input |= int(actions[pair[1]]["bit"])
	for action in ["race_shift_up", "race_shift_down"]:
		if held(action):
			input |= int(actions[action]["bit"])
	return input


## One tick's input byte: `input` through the race_input FILTER hook (tick: the tick it is for); the
## plugin actions held kept in tick_plugin_bits.
func tick_input(input: int, tick: int) -> int:
	tick_plugin_bits = plugin_bits()
	if host != null:
		var out := int(host.filter_hook("race_input", input, [tick])) & 0xFF
		if out != input:
			host.input_changed = true
		input = out
	return input


## The plugin actions held now, a bit each (plugin_bit), and the tick values' bits.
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


## Plugin action `action`'s bit number in plugin_bits, -1 for another action. There are PLUGIN_BITS
## (63) bits for every plugin's non-cosmetic actions and tick values together; add_action and
## add_tick_value refuse one that does not fit.
func plugin_bit(action: String) -> int:
	return plugin_actions.find(action)


func _process(delta: float) -> void:
	update(delta)


## This frame's input_frame hook and just_pressed / just_released (once a frame: the first call).
func update(delta: float) -> void:
	var frame := Engine.get_process_frames()
	if frame == _updated:
		return
	_updated = frame
	if controllers != null:
		controllers.frame(delta)
	if host != null:
		host.call_hook("input_frame", [self, delta])
	_pressed.clear()
	_released.clear()
	for action in order:
		var on := held(action)
		if on != bool(_was.get(action, false)):
			_was[action] = on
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


## A binding from its name: a key (OS.find_keycode_from_string: "Up", "Shift+F1") as a positive
## number, "mouse:left" / "mouse:right" / "mouse:middle" as the button's negative; 0 when it is
## neither.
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


## The code the BIOS keyboard buffer gives for a key: ASCII, or the scan code << 8 (kb_get_char).
static func bios_code(event: InputEventKey) -> int:
	# F1-F10 give scan codes 3Bh-44h, with Shift 54h-5Dh (the track editor's categories)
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


## The pressable action of `groups` (in order) binding `b`: its name; "-" when a group's action has
## `b` among its defaults but no longer binds it (moved: the key gives nothing; not for group
## "plugin", whose keys have no meaning of the original's to take away); "" for none.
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


## `b` matches one of `list`: the same, or a binding without modifiers of its key.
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
