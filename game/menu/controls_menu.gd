class_name ControlsMenu
extends RefCounted
## The Options menu's Controls pages (not in the original, whose Controls picks keyboard, joystick or
## mouse: MISC "mid", do_key/joy/mou_restext; a deviation): kind 2 dialogs in the original's look
## (Dialog.show), screen "controls". No flags or env vars.
##   Controls      the controllers connected (greyed), Rumble and Lights (Game.controllers, none in a
##                 scripted launch), Menus.controls' entries: plugins' settings, the game's Keys and
##                 buttons ("player_1": PlayerBindings, "<name> controls" with player 1 named: InputRouter.player_label), plugins'
##                 binding pages (a plugin's other player's), Done
##   bindings (edit, for a player's keys and buttons and any binding source a plugin gives): a list of
##   groups (race, camera, replay panel, menus, track editor, window, plugins' actions), the player's settings
##   (Menus.controls' entries with the source's player: a plugin's stick setting) and
##   all back to the defaults (every action's), then the group's actions, PER_PAGE at a time ("More" turns the
##   page), each with its number of bindings ("Accelerate: 2 bindings", "1 binding", "none"); an
##   action picked: its bindings one a line (PER_PAGE at a time, "More"), Add, Done; a binding picked
##   is taken off. Add (the source's capture): a box asks for a key or a button; the one pressed is
##   added to the action, or taken off when it is there; one an action read at the same time has
##   (InputRouter.CONTEXTS) asks first: Replace, Pick another or Cancel (_add). Esc (a key, or a device's button for it) or
##   WAIT_SECONDS of nothing leaves it as it was. A key with modifiers is bound with them (Shift+F1);
##   a modifier let go with no other key is bound alone (Ctrl). The action's page comes back after
##   each change.
## A binding source is a BindingSource: title (String), bound(action) -> Array, name(binding) -> String,
## add(action, binding), remove(action, binding), capture(menu: ControlsMenu, action) (awaited: the
## binding pressed, "" for none) and reset_all(), and may have clashes_on(a, b, binding) or
## clashes(a, b) -> bool (two actions read at the same time on one binding of it are a clash; without
## either they always are), actions_in(group)
## -> PackedStringArray (the group's actions on its pages; without it InputRouter.actions_in's),
## reset_actions(actions) (only those back to their defaults) and real(action) with `inner` (a page
## whose entries stand for other actions, kept by the source `inner`: a plugin's other player,
## add_action's "mirrors"; its clashes are looked for in `inner` under the real names). With another
## player's copies of actions there, the player's page is Player 1 controls and leaves the copies out. The
## keyboard's (KeyBindings, inside PlayerBindings) keeps its keys through InputRouter (settings.cfg [input]); every action,
## a plugin's (InputRouter.add_action) too, is bound here, so no plugin has a key setting of its own.

const PER_PAGE := 8
const WAIT_SECONDS := 5.0
const GROUPS := [["race", "Race"], ["camera", "Cameras"], ["replay", "Replay panel"], ["menu", "Menus"], ["editor", "Track editor"], ["window", "Window"], ["plugin", "Plugins' actions"]]

var screen: MenuScreen
var menus: Menus
var input: InputRouter


func _init(owner: Menus) -> void:
	menus = owner
	screen = owner.screen
	input = owner.game.input


func run(config: Dictionary) -> Variant:
	var pads: Controllers = menus.game.controllers if menus.game != null else null
	var initial := -1
	while true:
		# each line [kind, label, greyed, plugin entry]: the controllers' (when the game has them), then
		# Menus.controls' entries but a player's settings (on that player's page)
		var lines := []
		if pads != null:
			lines.append(["devices", pads.devices_label(), true, {}])
			lines.append(["rumble", "Rumble: " + ("On" if pads.rumble_on else "Off"), false, {}])
			lines.append(["lights", "Lights: " + ("Car colour" if pads.lights_on else "Off"), false, {}])
		for entry: Dictionary in menus.controls.duplicate():
			if int(entry.get("player", 0)) != 0:
				continue
			lines.append(["plugin", _entry_label(entry), _entry_greyed(entry), entry])
		var text := "Controls]}"
		var greyed := []
		for line: Array in lines:
			text += "[%s]" % fit(str(line[1]))
			greyed.append(1 if line[2] else 0)
		text += "}[Done]"
		greyed.append(0)
		if initial < 0 or initial >= greyed.size() or greyed[initial] != 0:
			initial = greyed.find(0)
		var pick := await Dialog.show(screen, 2, true, text, -1, -1, Dialog.BORDER_COLOUR, greyed, initial)
		initial = pick
		if pick < 0 or pick >= lines.size():
			return null
		match str(lines[pick][0]):
			"rumble":
				pads.set_rumble(not pads.rumble_on)
				pads.rumble(0.3, 0.6, 0.3)
			"lights":
				pads.set_lights(not pads.lights_on)
			"plugin":
				var result: Variant = await menus.entry_run(lines[pick][3], "run", [self, config])
				if result != null:
					return result
	return null


## Binding source `source`'s pages: the groups of actions, then a group's, then an action's.
func edit(source: BindingSource) -> void:
	var initial := 0
	while true:
		var shown := []
		var greyed := []
		var text := fit(str(source.title)) + "]}"
		for g: Array in GROUPS:
			if not _actions_of(source, g[0]).is_empty():
				shown.append(g[0])
				greyed.append(0)
				text += "[%s]" % g[1]
		# the player's settings (Menus.controls' entries with this player)
		var settings: Array[Dictionary] = []
		for entry: Dictionary in menus.controls.duplicate():
			if source.player != 0 and int(entry.get("player", 0)) == source.player:
				settings.append(entry)
		if not settings.is_empty():
			text += "}"
		for entry: Dictionary in settings:
			text += "[%s]" % fit(_entry_label(entry))
			greyed.append(1 if _entry_greyed(entry) else 0)
		text += "}[All back to the defaults][Done]"
		greyed.append_array([0, 0])
		var reset := shown.size() + settings.size()
		var pick := await Dialog.show(screen, 2, true, text, -1, -1, Dialog.BORDER_COLOUR, greyed, initial)
		initial = maxi(pick, 0)
		if pick < 0 or pick == reset + 1:
			return
		if pick == reset:
			source.reset_all()
		elif pick >= shown.size():
			await menus.entry_run(settings[pick - shown.size()], "run", [self, {}])
		else:
			await _actions(shown[pick], source)


## The group's actions, PER_PAGE at a time, each with how many bindings it has.
func _actions(group: String, source: BindingSource) -> void:
	var all := _actions_of(source, group)
	var pages := maxi(1, ceili(all.size() / float(PER_PAGE)))
	var page := 0
	var initial := 0
	while true:
		var list := all.slice(page * PER_PAGE, (page + 1) * PER_PAGE)
		var text := ""
		for action in list:
			var n: int = (source.bound(action) as Array).size()
			var count_text := "none" if n == 0 else ("1 binding" if n == 1 else "%d bindings" % n)
			text += "[%s]" % fit("%s: %s" % [input.label(action), count_text])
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
		await _action(list[pick], source)


## One action's bindings, one a line (PER_PAGE at a time): one picked is taken off, Add waits for a
## press (the set's capture), and the page comes back after each change, on Add again after an Add.
func _action(action: String, source: BindingSource) -> void:
	var page := 0
	var initial := 0
	var on_add := false
	while true:
		var bound: Array = source.bound(action)
		var pages := maxi(1, ceili(bound.size() / float(PER_PAGE)))
		page = mini(page, pages - 1)
		var list := bound.slice(page * PER_PAGE, (page + 1) * PER_PAGE)
		var text := fit(input.label(action)) + "]}"
		if list.is_empty():
			text += "Nothing bound]"
		for binding: String in list:
			text += "[%s]" % fit(str(source.name(binding)))
		var more := -1
		var count := list.size()
		if pages > 1:
			more = count
			count += 1
			text += "}[More (page %d of %d)]" % [page + 1, pages]
		var add := count
		text += "}[Add][Done]"
		if on_add:
			initial = add
		on_add = false
		var pick := await Dialog.show(screen, 2, true, text, -1, -1, Dialog.BORDER_COLOUR, [], mini(initial, add + 1))
		if pick < 0 or pick == add + 1:
			return
		initial = pick
		if pick == more:
			page = (page + 1) % pages
		elif pick == add:
			await _add(action, source)
			on_add = true
		else:
			source.remove(action, list[pick])


## Add: the source's capture; a binding the action has is taken off, a new one added, unless actions
## read at the same time (InputRouter.share_context) have it: then a box names them and asks Replace
## (taken off them, added here), Pick another (capture again) or Cancel (Esc too).
func _add(action: String, source: BindingSource) -> void:
	var binding: String = await source.capture(self, action)
	# a page whose entries stand for other actions (real) looks for clashes in its `inner` source
	var mirrored: bool = source.has_method("real")
	var base = source.inner if mirrored else source
	var real := str(source.real(action)) if mirrored else action
	while binding != "":
		var bound: Array = source.bound(action)
		if binding in bound:
			source.remove(action, binding)
			return
		var others := []
		for other in input.order:
			if other != real and input.share_context(real, other) and binding in (base.bound(other) as Array) \
					and _clash(base, real, other, binding):
				others.append(other)
		if others.is_empty():
			source.add(action, binding)
			return
		var text := "%s is already bound to]" % fit(str(source.name(binding)))
		for i in mini(others.size(), 3):
			text += "%s]" % fit(_clash_name(others[i]))
		if others.size() > 3:
			text += "and %d more]" % (others.size() - 3)
		text += "}[Replace][Pick another][Cancel]"
		var pick := await Dialog.show(screen, 2, true, text, -1, -1, Dialog.BORDER_COLOUR, [], 1)
		match pick:
			0:
				for other: String in others:
					base.remove(other, binding)
				source.add(action, binding)
				return
			1:
				binding = await source.capture(self, action)
			_:
				return


## A clashing action as the clash box names it: its label and group, another player's copy in the
## group of the action it copies ("Player 2: brake (Race)"), the player's own action with player 1's
## name (InputRouter.player_label) while another player's copies are there.
func _clash_name(action: String) -> String:
	var of := str(input.actions[action].get("mirrors", ""))
	if of != "" and input.actions.has(of):
		return "%s (%s)" % [input.label(action), _group_name(of)]
	var label := input.label(action)
	var player := input.player_label(1)
	for other: String in input.order:
		if player != "" and str(input.actions[other].get("mirrors", "")) == action:
			label = "%s: %s" % [player, label]
			break
	return "%s (%s)" % [label, _group_name(action)]


## Actions `a` and `b` both on `binding` of `source` clash (its clashes_on, else its clashes, else
## they do).
func _clash(source, a: String, b: String, binding: String) -> bool:
	if source.has_method("clashes_on"):
		return source.clashes_on(a, b, binding)
	return not source.has_method("clashes") or source.clashes(a, b)


## A Menus.controls entry's label and greying (one without a run is greyed).
func _entry_label(entry: Dictionary) -> String:
	var label: Variant = entry.get("label", entry.get("id", ""))
	return str(menus.entry_call(entry, "label")) if label is Callable else str(label)


func _entry_greyed(entry: Dictionary) -> bool:
	var g: Variant = entry.get("greyed", false)
	return not (entry.get("run") is Callable) or (bool(menus.entry_call(entry, "greyed")) if g is Callable else bool(g))


## The group's actions on `source`'s pages (its actions_in, else all of them).
func _actions_of(source, group: String) -> PackedStringArray:
	return source.actions_in(group) if source.has_method("actions_in") else input.actions_in(group)


## The Controls pages' name of the group of `action`.
func _group_name(action: String) -> String:
	var group: String = input.actions[action]["group"]
	for g: Array in GROUPS:
		if g[0] == group:
			return g[1]
	return group


## Esc on the keyboard, or a device's button for it: the menus' key queue emptied.
func esc_pressed() -> bool:
	var esc := false
	var key := screen.read_key()
	while key != 0:
		esc = esc or key == MenuScreen.KEY_ESC_CODE
		key = screen.read_key()
	return esc


## A label without dialog control characters, cut to fit (PluginsPage.fit).
func fit(label: String) -> String:
	return PluginsPage.fit(screen.font, label)


## The keyboard's binding source: every action's keys (InputRouter.bindings, bind, reset).
class KeyBindings extends BindingSource:
	var router: InputRouter

	func _init(input_router: InputRouter) -> void:
		title = "Keyboard keys"
		router = input_router

	## The group's actions but another player's copies (their own pages edit them).
	func actions_in(group: String) -> PackedStringArray:
		var out := PackedStringArray()
		for action in router.actions_in(group):
			if not router.is_mirror(action):
				out.append(action)
		return out

	func bound(action: String) -> Array:
		return Array(router.bindings(action))

	func name(binding: String) -> String:
		return binding

	func add(action: String, binding: String) -> void:
		var keys := router.bindings(action)
		keys.append(binding)
		router.bind(action, keys)

	func remove(action: String, binding: String) -> void:
		var keys := router.bindings(action)
		keys.remove_at(keys.find(binding))
		router.bind(action, keys)

	## The actions these pages show back to their default keys (another player's copies kept).
	func reset_all() -> void:
		for action in router.order:
			if not router.is_mirror(action):
				router.reset(action)

	func reset_actions(actions: PackedStringArray) -> void:
		for action in actions:
			router.reset(action)

	## A box asks for a key; the one pressed by its name ("" for Esc or none in time).
	func capture(menu: ControlsMenu, action: String) -> String:
		var screen := menu.screen
		await Dialog.show(screen, 0, true, "%s]}Press a key.]Pressed again: taken off.]Esc or 5 seconds: as it was.]" % menu.fit(menu.input.label(action)), -1, -1, Dialog.BORDER_COLOUR)
		var state := begin_capture(menu)
		var key := 0
		var waited := 0.0
		screen.timer_get_delta()
		while key == 0 and waited < WAIT_SECONDS:
			await screen.frame()
			waited += screen.timer_get_delta() / 100.0
			key = poll_capture(menu, state)
			if state.get("held", false):
				waited = 0.0
		end_capture(menu)
		Dialog.restore_saved(screen)
		return InputRouter.binding_name(key) if key != 0 and (key & KEY_CODE_MASK) != KEY_ESCAPE else ""

	## A capture begun (capture's, PlayerBindings'): the keys pressed before it forgotten.
	static func begin_capture(menu: ControlsMenu) -> Dictionary:
		while menu.screen.read_key() != 0:
			pass
		menu.input.last_key = 0
		return {"modifier": KEY_NONE, "held": false}

	## This frame's key since begin_capture (0 none yet; KEY_ESCAPE for Esc, the keyboard's or a
	## device's); a modifier waits for the key that comes with it, or is the key when let go first
	## (`state` "held" true the frame it is pressed).
	static func poll_capture(menu: ControlsMenu, state: Dictionary) -> int:
		var last := menu.input.last_key
		menu.input.last_key = 0
		var modifier: Key = state["modifier"]
		state["held"] = false
		if last != 0 and (last & KEY_CODE_MASK) in [KEY_SHIFT, KEY_CTRL, KEY_ALT, KEY_META]:
			state["modifier"] = (last & KEY_CODE_MASK) as Key
			state["held"] = true
			return 0
		if last != 0:
			return last
		if modifier != KEY_NONE and not Input.is_key_pressed(modifier):
			return modifier
		if modifier == KEY_NONE and menu.esc_pressed():
			return KEY_ESCAPE  # a device's Esc (the menus' key queue); the keyboard's comes as last_key
		return 0

	## The capture ended: the menus' key queue emptied.
	static func end_capture(menu: ControlsMenu) -> void:
		while menu.screen.read_key() != 0:
			pass
