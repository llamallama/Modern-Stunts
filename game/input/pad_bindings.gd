class_name PadBindings
extends BindingSource
## The Controls pages' source for controller buttons and stick directions, named
## as the first connected controller names them; mirror actions excluded.

var plugin: Controllers


func _init(owner: Controllers) -> void:
	plugin = owner
	title = "Controller buttons"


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


## Mirrors (another player's copies of an action) have a page of their own.
func actions_in(group: String) -> PackedStringArray:
	var out := PackedStringArray()
	for action in plugin.input.actions_in(group):
		if not plugin.input.is_mirror(action):
			out.append(action)
	return out


func reset_all() -> void:
	var actions := PackedStringArray()
	for action: String in plugin.user_bindings:
		if not plugin.input.is_mirror(action):
			actions.append(action)
	plugin.reset_bindings(actions)


func reset_actions(actions: PackedStringArray) -> void:
	plugin.reset_bindings(actions)


## "" for Esc or nothing in time; returns once the press is let go.
func capture(menu: ControlsMenu, action: String) -> String:
	var screen := menu.screen
	await Dialog.show(screen, 0, true, "%s]}Press a button or move a stick.]Pressed again: taken off.]Esc or 5 seconds: as it was.]" % menu.fit(menu.input.label(action)), -1, -1, Dialog.BORDER_COLOUR)
	var before := begin_capture()
	var waited := 0.0
	var got := []
	screen.timer_get_delta()
	while got.is_empty() and waited < ControlsMenu.WAIT_SECONDS:
		await screen.frame()
		waited += screen.timer_get_delta() / 100.0
		if menu.esc_pressed():
			break
		got = poll_capture(before)
	await end_capture(screen, got)
	Dialog.restore_saved(screen)
	return str(got[1]) if not got.is_empty() else ""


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
