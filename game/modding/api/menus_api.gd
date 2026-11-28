extends "api_group.gd"
## The menus object that _menus_ready passes: entries, screens, the main menu,
## messages and the race setup; switch-off takes out what it added.

## The menus that add_entry knows, by the name a plugin gives.
const _TABLES := {"options": "options_buttons", "extras": "extras", "controls": "controls",
	"display": "display_options"}
## The keys of Menus.config that race_setup copies.
const SETUP_KEYS := ["car", "paint", "transmission", "opponent", "opp_car", "opp_paint", "opp_transmission", "human_opponent", "track"]
## The entry keys only the game sets; add_entry drops them from a plugin's spec.
const _CORE_KEYS := ["core", "mop"]
## The entry ids the game adds itself; add_entry refuses them.
const _CORE_IDS := ["plugins", "extras"]
## The characters that Dialog reads as layout, left out of a plugin's text.
const _DIALOG_MARKS := ["[", "]", "}", "@"]


func _init(record: PluginRecord) -> void:
	super(record, "menus")


## Entry `entry_id` on `menu` ("options", "extras", "controls", "display"),
## before `before_id`. False for another menu, or an empty or taken id.
func add_entry(menu: String, entry_id: String, spec: Dictionary, before_id := "") -> bool:
	if _off("add_entry"):
		return false
	if not _TABLES.has(menu):
		return _refuse("add_entry", "no menu %s" % menu)
	if entry_id.is_empty():
		return _refuse("add_entry", "an entry id is empty")
	if _CORE_IDS.has(entry_id):
		return _refuse("add_entry", "entry %s is the game's own" % entry_id)
	for table: String in _TABLES.values():
		if (_menus().get(table) as Array).any(func(e: Dictionary) -> bool: return e.get("id", "") == entry_id):
			return _refuse("add_entry", "entry %s is taken" % entry_id)
	var entry := spec.duplicate()
	for key: String in _CORE_KEYS:
		entry.erase(key)
	entry["id"] = entry_id
	entry["owner"] = _id()
	Menus.insert_before(_menus().get(_TABLES[menu]), entry, before_id)
	return true


## The main menu drawn by `make`() -> StuntsSprite; Callable() lets go. False
## while another plugin has it.
func set_main_picture(make: Callable) -> bool:
	if _off("set_main_picture") or _held_by_other("set_main_picture", _menus().main_picture, "the main picture"):
		return false
	_menus().main_picture = {"owner": _id(), "make": make} if make.is_valid() else {}
	return true


## The click areas of the original's five buttons (menus.md); [] lets go.
## False while another plugin has them.
func set_main_areas(areas: Array[Dictionary]) -> bool:
	if _off("set_main_areas") or _held_by_other("set_main_areas", _menus().main_areas, "the main areas"):
		return false
	if areas.is_empty():
		_menus().main_areas = {}
		return true
	var five := Menus.default_areas()
	for i in mini(areas.size(), five.size()):
		five[i] = areas[i].duplicate()
	_menus().main_areas = {"owner": _id(), "areas": five}
	return true


## Main menu button `button_id` with hit area `area`, opening the screen
## that `make`() gives. False for an empty or taken id.
func add_main_button(button_id: String, make: Callable, area: Dictionary) -> bool:
	if _off("add_main_button"):
		return false
	if button_id.is_empty():
		return _refuse("add_main_button", "a button id is empty")
	if _menus().has_screen(button_id) or Menus.MENU_BUTTONS.has(button_id):
		return _refuse("add_main_button", "id %s is taken" % button_id)
	_menus().main_buttons.append({"id": button_id, "area": area.duplicate(), "make": make, "owner": _id()})
	return true


## Screen `screen_name` (menus.md) made by `make`(below); Callable() takes it
## out. False for an unknown screen.
func set_screen(screen_name: String, make: Callable) -> bool:
	if _off("set_screen"):
		return false
	if not _menus().has_screen(screen_name):
		return _refuse("set_screen", "no screen %s" % screen_name)
	var layers: Array = _menus().screen_layers.get(screen_name, [])
	var own := layers.find_custom(func(l: Dictionary) -> bool: return l["owner"] == _id())
	if not make.is_valid():
		if own >= 0:
			layers.remove_at(own)
	elif own >= 0:
		layers[own]["make"] = make
	else:
		layers.append({"owner": _id(), "make": make})
	if layers.is_empty():
		_menus().screen_layers.erase(screen_name)
	else:
		_menus().screen_layers[screen_name] = layers
	return true


## Shows `text` in the message box; await it. False outside the menus.
func show_message(text: String) -> bool:
	if _off("show_message"):
		return false
	if not _in_menus():
		return _refuse("show_message", "called outside the menus")
	await Dialog.show(_menus().screen, 1, true, _message_text(text), -1, -1, Dialog.BORDER_COLOUR)
	return true


## Shows `title` and `choices` ("" a gap); greyed, initial and the result are
## indexes into choices. -1 outside menus, and on backing out (no warning).
func ask(title: String, choices: PackedStringArray, greyed := PackedInt32Array(), initial := 0) -> int:
	if _off("ask") or not _in_menus():
		return -1
	var box := _ask_box(title, choices, greyed, initial)
	var picks: Array = box["choices"]
	if picks.is_empty():
		return -1
	var pick := await Dialog.show(_menus().screen, 2, true, box["text"], -1, -1, Dialog.BORDER_COLOUR,
		box["greyed"], box["initial"])
	return picks[pick] if pick >= 0 and pick < picks.size() else -1


## A copy of the race setup: car, paint, transmission, opponent, opp_car,
## opp_paint, opp_transmission, human_opponent, track.
func race_setup() -> Dictionary:
	if _off("race_setup"):
		return {}
	var setup := {}
	for key: String in SETUP_KEYS:
		setup[key] = _menus().config.get(key)
	return setup


## The car that the car menu shows for car `car` (0 the player's, 1 the
## opponent's): {car_id, paint}; empty while none shows (no warning).
func shown_car(car: int) -> Dictionary:
	if _off("shown_car"):
		return {}
	var game := _record.host.game
	if game == null or game.controllers == null or car < 0 or car > 1:
		return {}
	var shown: Array = game.controllers.picking if car == 0 else game.controllers.picking_opponent
	return {"car_id": str(shown[0]), "paint": int(shown[1])} if shown.size() == 2 else {}


## `text` as a Dialog message: a line per "\n", without Dialog's marks.
static func _message_text(text: String) -> String:
	var out := ""
	for line in _plain(text).split("\n"):
		out += line + "]"
	return out


## ask's Dialog: its text, greyed buttons and first button, and the index into
## `choices` of each button in order.
static func _ask_box(title: String, choices: PackedStringArray, greyed: PackedInt32Array, initial: int) -> Dictionary:
	var text := _message_text(title) + "}" if title != "" else ""
	var picks := []
	var off := []
	for i in choices.size():
		if choices[i] == "":
			text += "}"
			continue
		text += "[%s]" % _plain(choices[i]).replace("\n", " ")
		picks.append(i)
		off.append(1 if greyed.has(i) else 0)
	return {"text": text, "greyed": off, "initial": maxi(picks.find(initial), 0), "choices": picks}


static func _plain(text: String) -> String:
	for mark: String in _DIALOG_MARKS:
		text = text.replace(mark, "")
	return text


func _menus() -> Menus:
	return _record.host.menus


## The menu screen shows (not a race, and the menus are made).
func _in_menus() -> bool:
	var game := _record.host.game
	return _menus() != null and game != null and game.input != null and game.input.menus_on
