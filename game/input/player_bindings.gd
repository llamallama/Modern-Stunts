class_name PlayerBindings
extends BindingSource
## One Controls page for a player's keys ("Key: Up") and controller buttons
## ("Pad: LB"); one box takes whichever comes first. Mirrors excluded.

const KEY := "key:"
const PAD := "pad:"

var keys: ControlsMenu.KeyBindings
var pads: PadBindings


func _init(router: InputRouter, controllers: Controllers) -> void:
	keys = ControlsMenu.KeyBindings.new(router)
	pads = PadBindings.new(controllers) if controllers != null else null
	title = page_title(router)
	seat = 0


## "<name> controls" while a plugin names player 1, else "Keys and buttons".
static func page_title(router: InputRouter) -> String:
	var label := router.player_label(1)
	return label + " controls" if label != "" else "Keys and buttons"


## The group's actions. Without controllers, it leaves out button-only ones.
func actions_in(group: String) -> PackedStringArray:
	var out := keys.actions_in(group)
	if pads == null:
		out = PackedStringArray(Array(out).filter(keys.router.takes_keys))
	return out


func bound(action: String) -> Array:
	var out := []
	for k in keys.bound(action):
		out.append(KEY + str(k))
	if pads != null:
		for b in pads.bound(action):
			out.append(PAD + str(b))
	return out


func name(binding: String) -> String:
	if binding.begins_with(PAD):
		return "Pad: " + (pads.name(binding.trim_prefix(PAD)) if pads != null else binding.trim_prefix(PAD))
	return "Key: " + binding.trim_prefix(KEY)


func add(action: String, binding: String) -> void:
	if binding.begins_with(PAD):
		if pads != null:
			pads.add(action, binding.trim_prefix(PAD))
	else:
		keys.add(action, binding.trim_prefix(KEY))


func remove(action: String, binding: String) -> void:
	if binding.begins_with(PAD):
		if pads != null:
			pads.remove(action, binding.trim_prefix(PAD))
	else:
		keys.remove(action, binding.trim_prefix(KEY))


func reset_all() -> void:
	keys.reset_all()
	if pads != null:
		pads.reset_all()


func reset_actions(actions: PackedStringArray) -> void:
	keys.reset_actions(actions)
	if pads != null:
		pads.reset_actions(actions)


## Always on a key; on a button as PadBindings.clashes.
func clashes_on(a: String, b: String, binding: String) -> bool:
	return pads.clashes(a, b) if binding.begins_with(PAD) and pads != null else true


## "" for Esc or nothing in time; a button returns once let go.
func capture(menu: ControlsMenu, action: String) -> String:
	var screen := menu.screen
	var takes_keys := keys.router.takes_keys(action)
	var ask := "Press a key or a button." if takes_keys else "Press a button."
	if pads == null:
		ask = "Press a key."
	await Dialog.show(screen, 0, true, "%s]}%s]Pressed again: taken off.]Esc or %d seconds: as it was.]" % [menu.fit(menu.input.label(action)), ask, int(ControlsMenu.WAIT_SECONDS)], -1, -1, Dialog.BORDER_COLOUR)
	var state := ControlsMenu.KeyBindings.begin_capture(menu)
	var before := pads.begin_capture() if pads != null else {}
	var got := ""
	var pressed := []
	var waited := 0.0
	screen.timer_get_delta()
	while got == "" and waited < ControlsMenu.WAIT_SECONDS:
		await screen.frame()
		waited += screen.timer_get_delta() / 100.0
		var key := ControlsMenu.KeyBindings.poll_capture(menu, state)
		if state["held"]:
			waited = 0.0
		if key != 0:
			if (key & KEY_CODE_MASK) == KEY_ESCAPE:
				break
			if takes_keys:
				got = KEY + InputRouter.binding_name(key)
		elif pads != null:
			pressed = pads.poll_capture(before)
			if not pressed.is_empty():
				got = PAD + str(pressed[1])
	if pads != null:
		await pads.end_capture(screen, pressed)
	ControlsMenu.KeyBindings.end_capture(menu)
	Dialog.restore_saved(screen)
	return got
