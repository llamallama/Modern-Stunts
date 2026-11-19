class_name PadBindings
extends BindingSource
## The game controllers' binding source for the Controls pages (ControlsMenu.edit, from its
## "Controller buttons"): each action's controller buttons and stick directions, kept by Controllers
## (settings.cfg [controllers] bindings) and named as the first connected controller's entry names
## them (Controllers.binding_label: its names, then common_names).
## Add: a box asks for a button or a stick direction (ControlsMenu adds it, or takes it off, or asks
## about one bound elsewhere); Esc (a key, or a controller's button for it) or 5 seconds of nothing
## leaves it as it was. Another player's copies of an action (add_action's "mirrors") are left to a
## page of their own (the split screen plugin's Player 2 buttons). No flags or env vars.

var plugin: Controllers


func _init(owner: Controllers) -> void:
	plugin = owner
	title = plugin.buttons_title()  # "Player 1 buttons" with a player 2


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


## The group's actions on these pages: all but another player's copies of an action (add_action's
## "mirrors": a split screen's player 2), which a page of their own edits.
func actions_in(group: String) -> PackedStringArray:
	var out := PackedStringArray()
	for action in plugin.input.actions_in(group):
		if not plugin.input.is_mirror(action):
			out.append(action)
	return out


## The actions these pages show back to their default buttons (another player's copies kept).
func reset_all() -> void:
	var actions := PackedStringArray()
	for action: String in plugin.user_bindings:
		if not plugin.input.is_mirror(action):
			actions.append(action)
	plugin.reset_bindings(actions)


func reset_actions(actions: PackedStringArray) -> void:
	plugin.reset_bindings(actions)


## The button or stick direction pressed ("" for Esc or none in time), once let go.
func capture(menu: ControlsMenu, action: String) -> String:
	var screen := menu.screen
	var input := menu.input
	await Dialog.show(screen, 0, true, "%s]}Press a button or move a stick.]Pressed again: taken off.]Esc or 5 seconds: as it was." % menu.fit(input.label(action)), -1, -1, Dialog.BORDER_COLOUR)
	plugin.capturing = true
	for device in plugin.devices():
		input.release_source("joy%d" % device)
	var before := {}
	for device in plugin.devices():
		for binding in plugin.BINDING_NAMES:
			before["%d:%s" % [device, binding]] = plugin.binding_on(device, binding)
	var waited := 0.0
	var got := []
	screen.timer_get_delta()
	while got.is_empty() and waited < ControlsMenu.WAIT_SECONDS:
		await screen.frame()
		waited += screen.timer_get_delta() / 100.0
		if menu.esc_pressed():
			break
		for device in plugin.devices():
			for binding in plugin.BINDING_NAMES:
				var on: bool = plugin.binding_on(device, binding)
				if on and not before.get("%d:%s" % [device, binding], false):
					got = [device, binding]
					break
				before["%d:%s" % [device, binding]] = on
			if not got.is_empty():
				break
	if not got.is_empty():
		# until it is let go, so that it presses nothing
		while plugin.binding_on(got[0], got[1]):
			await screen.frame()
	for device in plugin.devices():
		plugin.settle(device)
	plugin.capturing = false
	Dialog.restore_saved(screen)
	return str(got[1]) if not got.is_empty() else ""


## Actions `a` and `b` on one button clash only when some connected controller gives both
## (InputRouter.routed_action: a split screen's controllers each give one player's actions); with
## none connected they do.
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
