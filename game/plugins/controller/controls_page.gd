extends RefCounted
## The controller plugin's Controls pages (main.gd puts them on the Options menu's Controls button):
## kind 2 dialogs in the original's look (Dialog.show). No flags or env vars.
##   Controls      the controllers connected (greyed), Rumble on or off, Analog steering on or off,
##                 Stick dead zone (0 to 50 % in fives, in turn), Controller buttons,
##                 Keyboard keys, Done
##   a list of groups (race, camera, replay panel, menus, track editor, plugins' actions) and all back
##   to the defaults (every action's), then the group's actions, PER_PAGE at a time ("More" turns the
##   page), each with its number of bindings ("Accelerate: 2 bindings", "1 binding", "none")
##   an action picked: its bindings one a line (PER_PAGE at a time, "More"), Add, Done; a binding
##   picked is taken off. Add: a box asks for a button or a stick direction (or a key); the one
##   pressed is added to the action, or taken off when it is there. Esc (a key, or a controller's
##   button for it) or 5 seconds of nothing leaves it as it was. A key with modifiers is bound with
##   them (Shift+F1); a modifier let go with no other key is bound alone (Ctrl). The action's page
##   comes back after each change. Controller bindings are named as the first connected
##   controller's entry names them (main.gd binding_label: its names, then common_names).
## Controller bindings are kept by main.gd (settings.cfg [plugin.controller] bindings), keys by the
## game's InputRouter ([input]).

const PER_PAGE := 8
const WAIT_SECONDS := 5.0
const GROUPS := [["race", "Race"], ["camera", "Cameras"], ["replay", "Replay panel"], ["menu", "Menus"], ["editor", "Track editor"], ["plugin", "Plugins' actions"]]

## The controller plugin (main.gd), untyped: its own methods are not StuntsPlugin's.
var plugin
var screen: MenuScreen


func _init(owner: StuntsPlugin) -> void:
	plugin = owner


func run(menu_screen: MenuScreen) -> void:
	screen = menu_screen
	var initial := 1
	while true:
		var names := PackedStringArray()
		for device in plugin.devices():
			names.append(str(plugin.entry_of(device).get("name", "Controller")))
		var connected := "Controllers: " + (", ".join(names) if not names.is_empty() else "none connected")
		var text := "Controls]}[%s]}[Rumble: %s][Analog steering: %s][Stick dead zone: %d%%][Controller buttons][Keyboard keys]}[Done]" % [_fit(connected), "On" if plugin.rumble_on else "Off", "On" if plugin.steering() else "Off", plugin.dead_zone()]
		var pick := await Dialog.show(screen, 2, true, text, -1, -1, Dialog.BORDER_COLOUR, [1, 0, 0, 0, 0, 0, 0], initial)
		initial = pick
		match pick:
			1:
				plugin.set_rumble(not plugin.rumble_on)
				plugin.rumble(0.3, 0.6, 0.3)
			2:
				plugin.set_steering(not plugin.steering())
			3:
				plugin.set_dead_zone((plugin.dead_zone() + 5) % 55)
			4:
				await _groups(true)
			5:
				await _groups(false)
			_:
				return


## The groups of actions; `pad` the controller's bindings, else the keyboard's.
func _groups(pad: bool) -> void:
	var initial := 0
	while true:
		var shown := []
		var text := ("Controller buttons" if pad else "Keyboard keys") + "]}"
		for g: Array in GROUPS:
			if not plugin.game.input.actions_in(g[0]).is_empty():
				shown.append(g[0])
				text += "[%s]" % g[1]
		text += "}[All back to the defaults][Done]"
		var pick := await Dialog.show(screen, 2, true, text, -1, -1, Dialog.BORDER_COLOUR, [], initial)
		initial = maxi(pick, 0)
		if pick < 0 or pick == shown.size() + 1:
			return
		if pick == shown.size():
			if pad:
				plugin.reset_bindings()
			else:
				for action in plugin.game.input.order:
					plugin.game.input.reset(action)
			continue
		await _actions(shown[pick], pad)


## The group's actions, PER_PAGE at a time, each with how many bindings it has.
func _actions(group: String, pad: bool) -> void:
	var input: InputRouter = plugin.game.input
	var all := input.actions_in(group)
	var pages := maxi(1, ceili(all.size() / float(PER_PAGE)))
	var page := 0
	var initial := 0
	while true:
		var list := all.slice(page * PER_PAGE, (page + 1) * PER_PAGE)
		var text := ""
		for action in list:
			var n := _bound(action, pad).size()
			var count_text := "none" if n == 0 else ("1 binding" if n == 1 else "%d bindings" % n)
			text += "[%s]" % _fit("%s: %s" % [input.label(action), count_text])
		var more := -1
		var count := list.size()
		if pages > 1:
			more = count
			count += 1
			text += "}[More (page %d of %d)]" % [page + 1, pages]
		text += "}[Done]"
		var pick := await Dialog.show(screen, 2, true, text, -1, -1, Dialog.BORDER_COLOUR, [], initial)
		if pick < 0 or pick == count:
			return
		initial = pick
		if pick == more:
			page = (page + 1) % pages
			continue
		await _action(list[pick], pad)


## One action's bindings, one a line (PER_PAGE at a time): one picked is taken off, Add waits for a
## press (_wait_button, _wait_key), and the page comes back after each change.
func _action(action: String, pad: bool) -> void:
	var input: InputRouter = plugin.game.input
	var page := 0
	var initial := 0
	while true:
		var bound := _bound(action, pad)
		var pages := maxi(1, ceili(bound.size() / float(PER_PAGE)))
		page = mini(page, pages - 1)
		var list := bound.slice(page * PER_PAGE, (page + 1) * PER_PAGE)
		var text := _fit(input.label(action)) + "]}"
		if list.is_empty():
			text += "Nothing bound]"
		for binding in list:
			text += "[%s]" % _fit(_name(binding, pad))
		var more := -1
		var count := list.size()
		if pages > 1:
			more = count
			count += 1
			text += "}[More (page %d of %d)]" % [page + 1, pages]
		var add := count
		text += "}[Add][Done]"
		var pick := await Dialog.show(screen, 2, true, text, -1, -1, Dialog.BORDER_COLOUR, [], mini(initial, add + 1))
		if pick < 0 or pick == add + 1:
			return
		initial = pick
		if pick == more:
			page = (page + 1) % pages
		elif pick == add:
			if pad:
				await _wait_button(action)
			else:
				await _wait_key(action)
		elif pad:
			plugin.toggle_binding(action, list[pick], _entry())
		else:
			var keys := input.bindings(action)
			keys.remove_at(keys.find(list[pick]))
			input.bind(action, keys)


## What is bound to `action`: the controller's binding names (as main.gd keeps them), or the keys.
func _bound(action: String, pad: bool) -> Array:
	if pad:
		return plugin.bindings_of(action, _entry())
	return Array(plugin.game.input.bindings(action))


## A binding as the pages show it: a controller's named as the first connected one's names it.
func _name(binding: String, pad: bool) -> String:
	return plugin.binding_label(binding, _entry()) if pad else binding


func _entry() -> Dictionary:
	var devices: Array = plugin.devices()
	return plugin.entry_of(devices[0]) if not devices.is_empty() else {}


func _wait_button(action: String) -> void:
	var input: InputRouter = plugin.game.input
	await Dialog.show(screen, 0, true, "%s]}Press a controller button or move a stick:]it is added, or taken off when it is there.]Esc or 5 seconds: as it was." % _fit(input.label(action)), -1, -1, Dialog.BORDER_COLOUR)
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
	while got.is_empty() and waited < WAIT_SECONDS:
		await screen.frame()
		waited += screen.timer_get_delta() / 100.0
		if _esc():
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
		plugin.toggle_binding(action, got[1], plugin.entry_of(got[0]))
		# until it is let go, so that it presses nothing
		while plugin.binding_on(got[0], got[1]):
			await screen.frame()
	for device in plugin.devices():
		plugin.settle(device)
	plugin.capturing = false
	Dialog.restore_saved(screen)


func _wait_key(action: String) -> void:
	var input: InputRouter = plugin.game.input
	await Dialog.show(screen, 0, true, "%s]}Press a key: it is added, or taken off when it is there.]Esc or 5 seconds: as it was." % _fit(input.label(action)), -1, -1, Dialog.BORDER_COLOUR)
	while screen.read_key() != 0:
		pass
	input.last_key = 0
	var key := 0
	var modifier := KEY_NONE
	var waited := 0.0
	screen.timer_get_delta()
	while key == 0 and waited < WAIT_SECONDS:
		await screen.frame()
		waited += screen.timer_get_delta() / 100.0
		var last := input.last_key
		input.last_key = 0
		if last != 0 and (last & KEY_CODE_MASK) in [KEY_SHIFT, KEY_CTRL, KEY_ALT, KEY_META]:
			# a modifier: the key that comes with it, or itself when let go first
			modifier = (last & KEY_CODE_MASK) as Key
			waited = 0.0
		elif last != 0:
			key = last
		elif modifier != KEY_NONE and not Input.is_key_pressed(modifier):
			key = modifier
		elif modifier == KEY_NONE and _esc():
			# a controller's Esc (the menus' key queue); the keyboard's comes as last_key
			key = KEY_ESCAPE
	while screen.read_key() != 0:
		pass
	if key != 0 and (key & KEY_CODE_MASK) != KEY_ESCAPE:
		var name := InputRouter.binding_name(key)
		var keys := input.bindings(action)
		if name in keys:
			keys.remove_at(keys.find(name))
		else:
			keys.append(name)
		input.bind(action, keys)
	Dialog.restore_saved(screen)


## Esc on the keyboard: the menus' key queue emptied.
func _esc() -> bool:
	var esc := false
	var key := screen.read_key()
	while key != 0:
		esc = esc or key == MenuScreen.KEY_ESC_CODE
		key = screen.read_key()
	return esc


func _fit(label: String) -> String:
	return PluginsPage.fit(screen.font, label)
