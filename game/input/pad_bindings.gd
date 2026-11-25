class_name PadBindings
extends RefCounted
## PlayerBindings' controller half: buttons and stick directions, named as the
## first connected controller names them; mirror actions excluded.

var plugin: Controllers


func _init(owner: Controllers) -> void:
	plugin = owner


func bound(action: String) -> Array:
	return plugin.bindings_of(action, _entry())


func name(binding: String) -> String:
	return plugin.binding_label(binding, _entry())


func add(action: String, binding: String) -> void:
	if not binding in bound(action):
		plugin.toggle_binding(action, binding, _entry())


func remove(action: String, binding: String) -> void:
	if binding in bound(action):
		plugin.toggle_binding(action, binding, _entry())


func reset_all() -> void:
	var actions := PackedStringArray()
	for action: String in plugin.user_bindings:
		if not plugin.input.is_mirror(action):
			actions.append(action)
	plugin.reset_bindings(actions)


func reset_actions(actions: PackedStringArray) -> void:
	plugin.reset_bindings(actions)


## The controllers give no actions meanwhile; what each holds now is ignored.
func begin_capture() -> Dictionary:
	plugin.capturing = true
	var before := {}
	for device in plugin.devices():
		plugin.input.release_source("joy%d" % device)
		for binding in plugin.BINDING_NAMES:
			before["%d:%s" % [device, binding]] = plugin.binding_on(device, binding)
	return before


## [device, binding], [] for none.
func poll_capture(before: Dictionary) -> Array:
	for device in plugin.devices():
		for binding in plugin.BINDING_NAMES:
			var on: bool = plugin.binding_on(device, binding)
			if on and not before.get("%d:%s" % [device, binding], false):
				return [device, binding]
			before["%d:%s" % [device, binding]] = on
	return []


## Waits for `got` to be let go, so it presses nothing.
func end_capture(screen: MenuScreen, got: Array) -> void:
	if not got.is_empty():
		while plugin.binding_on(got[0], got[1]):
			await screen.frame()
	for device in plugin.devices():
		plugin.settle(device)
	plugin.capturing = false


## Only when a connected controller gives both (a plugin may route each to one
## player); with none connected they do.
func clashes(a: String, b: String) -> bool:
	var devices: Array = plugin.devices()
	if devices.is_empty():
		return true
	for device: int in devices:
		var source := "joy%d" % device
		if plugin.input.routed_action(source, a) != "" and plugin.input.routed_action(source, b) != "":
			return true
	return false


func _entry() -> Dictionary:
	var devices: Array = plugin.devices()
	return plugin.entry_of(devices[0]) if not devices.is_empty() else {}
