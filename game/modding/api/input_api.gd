extends "api_group.gd"
## The entry object's `input`: actions, tick values, routes, the Controls
## label and the controllers; switch-off removes them and stops its rumble.

## The keys of an action's spec that input.md lists.
const SPEC_KEYS := ["label", "keys", "group", "cosmetic", "pad", "mirrors", "code"]
## InputRouter numbers its players from 1, so seat 0 is player 1.
const _SEAT_0_PLAYER := 1

## The controllers this plugin rumbled, as device -> true.
var _rumbled := {}


func _init(record: PluginRecord) -> void:
	super(record, "input")


## Action `action_id` (spec keys in input.md); false for an empty or taken id,
## or when the plugin bits are used up.
func add_action(action_id: String, spec := {}) -> bool:
	if _off("add_action"):
		return false
	if action_id.is_empty():
		return _refuse("add_action", "an action id is empty")
	if _router().has_action(action_id):
		return _refuse("add_action", "action %s is taken" % action_id)
	if not bool(spec.get("cosmetic", false)) and _router().free_plugin_bits() < 1:
		return _refuse("add_action", "the plugin bits are used up")
	var entry := spec.duplicate()
	entry["owner"] = _id()
	return _router().add_action(action_id, entry)


## Action `action_id`'s spec (input.md); empty for an unknown action (no
## warning).
func spec_of(action_id: String) -> Dictionary:
	if _off("spec_of") or not _router().has_action(action_id):
		return {}
	var action: Dictionary = _router().actions[action_id]
	var spec := {}
	for key: String in SPEC_KEYS:
		if action.has(key):
			spec[key] = action[key]
	return spec.duplicate(true)


## The actions of `group` (input-actions.md) in order; every action for "".
func actions_in(group: String) -> PackedStringArray:
	if _off("actions_in"):
		return PackedStringArray()
	if group.is_empty():
		return _router().order.duplicate()
	return _router().actions_in(group)


## A number that grows whenever an action is added or removed.
func revision() -> int:
	if _off("revision"):
		return 0
	return _router().revision


## True while action `action_id` is held.
func held(action_id: String) -> bool:
	if _off("held"):
		return false
	return _router().held(action_id)


## A `width`-bit number (1 to 32) recorded each race tick; false for an empty
## or taken id, a bad width, or when the plugin bits are used up.
func add_tick_value(value_id: String, width: int) -> bool:
	if _off("add_tick_value"):
		return false
	if value_id.is_empty():
		return _refuse("add_tick_value", "a tick value id is empty")
	if _router().tick_value_owner(value_id) != "":
		return _refuse("add_tick_value", "tick value %s is taken" % value_id)
	if width < 1 or width > 32:
		return _refuse("add_tick_value", "the width %d is not 1 to 32" % width)
	if _router().free_plugin_bits() < width:
		return _refuse("add_tick_value", "the plugin bits are used up")
	return _router().add_tick_value(value_id, width, _id())


## The plugin's tick value for the ticks from now on, masked to its width;
## false when the plugin has no such value.
func set_tick_value(value_id: String, value: int) -> bool:
	if _off("set_tick_value"):
		return false
	if _router().tick_value_owner(value_id) != _id():
		return _refuse("set_tick_value", "this plugin has no tick value %s" % value_id)
	_router().set_tick_value(value_id, value)
	return true


## Names seat 0 on the Controls pages; "" gives back the default. False
## while another plugin has it.
func set_controls_label(label: String) -> bool:
	if _off("set_controls_label"):
		return false
	var owner := _router().label_owner(_SEAT_0_PLAYER)
	if owner != "" and owner != _id():
		return _refuse("set_controls_label", "plugin %s has the label" % owner)
	_router().set_player_label(_SEAT_0_PLAYER, label, _id())
	return true


## The bindings of every action, for a Controls page of the plugin's own.
func bindings() -> PlayerBindings:
	if _off("bindings"):
		return null
	return PlayerBindings.new(_router(), _pads())


## Source `source` gives `map`'s actions ("" none) and lets go of what it
## held; {} undoes it. False for the keyboard, or another plugin's route.
func set_route(source: String, map: Dictionary) -> bool:
	if _off("set_route"):
		return false
	if source.is_empty():
		return _refuse("set_route", "the keyboard cannot be routed")
	var owner := _router().route_owner(source)
	if owner != "" and owner != _id():
		return _refuse("set_route", "plugin %s routes %s" % [owner, source])
	if map.is_empty():
		_router().unroute_source(source)
	else:
		_router().route_source(source, map, _id())
	return true


## The connected controllers of seat `seat`, or of every seat for -1.
func controllers(seat := -1) -> Array[int]:
	var out: Array[int] = []
	if _off("controllers") or _pads() == null:
		return out
	if seat == -1:
		out.assign(_pads().devices())
	elif seat == 0 or seat == 1:
		out = _pads().seat_devices(seat)
	return out


## Rumble on controller `device` (-1 the one used last), 0 to 1 per motor;
## false when there is no such controller (no warning).
func rumble(device: int, weak: float, strong: float, seconds: float) -> bool:
	if _off("rumble") or _pads() == null:
		return false
	var reached := _pads().rumble(weak, strong, seconds, device)
	if reached.is_empty():
		return false
	if _rumbled.is_empty():
		_record.add(_stop_own_rumble)
	for d: int in reached:
		_rumbled[d] = true
	return true


## Stops all rumble on `device`, -1 as rumble's; false as rumble.
func stop_rumble(device: int) -> bool:
	if _off("stop_rumble") or _pads() == null:
		return false
	return not _pads().stop_rumble(device).is_empty()


## True when a stick or trigger bound to `action_id` gives a reading.
func has_stick(action_id: String) -> bool:
	if _off("has_stick") or _pads() == null:
		return false
	return _pads().stick(action_id, 0.0)[0]


## That reading past `dead_zone`, -1 to 1; 0.0 when has_stick is false (no
## warning).
func stick(action_id: String, dead_zone: float) -> float:
	if _off("stick") or _pads() == null:
		return 0.0
	return _pads().stick(action_id, dead_zone)[1]


## Controller `device`'s light, kept for a controller that connects later;
## null gives it back.
func set_light(device: int, color: Variant) -> void:
	if _off("set_light") or _pads() == null:
		return
	_pads().set_light(device, color, _id())


## Controller `device`'s rumble switch, kept as set_light's; null gives it
## back.
func set_device_rumble(device: int, on: Variant) -> void:
	if _off("set_device_rumble") or _pads() == null:
		return
	_pads().set_device_rumble(device, on, _id())


## Controller `device` rumbles for car `car` while a player drives it, as
## seat 0's do for car 0, less the RUMBLE_KINDS in `off`; car -1 lets go.
## False for another car number, or while another plugin has the device;
## without controllers (no warning).
func set_car_rumble(device: int, car: int, off := PackedStringArray()) -> bool:
	if _off("set_car_rumble"):
		return false
	if car < -1 or car > 1:
		return _refuse("set_car_rumble", "no car %d" % car)
	if _pads() == null:
		return false
	var owner := _pads().car_rumble_owner(device)
	if owner != "" and owner != _id():
		return _refuse("set_car_rumble", "plugin %s rumbles controller %d for a car" % [owner, device])
	_pads().set_car_rumble(device, car, Array(off), _id())
	return true


## Car `car_id`'s light color in paint job `paint`; white when the car cannot
## be read (no warning).
func car_light(car_id: String, paint: int) -> Color:
	if _off("car_light") or _pads() == null:
		return Color.WHITE
	return _pads().car_light(car_id, paint)


## True while a Controls page captures a new binding.
func capturing() -> bool:
	if _off("capturing") or _pads() == null:
		return false
	return _pads().capturing


func _router() -> InputRouter:
	return _record.host.game.input


## Null in a scripted launch.
func _pads() -> Controllers:
	return _record.host.game.controllers


func _stop_own_rumble() -> void:
	if _pads() != null:
		for d: int in _rumbled:
			_pads().stop_rumble(d)
	_rumbled.clear()
