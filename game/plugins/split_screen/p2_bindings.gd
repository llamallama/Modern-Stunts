extends BindingSource
## Player 2's Controls pages: player 1's actions listed, each standing for its
## player 2 copy ("mirrors"), whose bindings `inner` (PlayerBindings) keeps.

var inner
var input: InputRouter
var _copy := {}


func _init(inner_source, router: InputRouter, page_title: String) -> void:
	inner = inner_source
	input = router
	title = page_title
	player = 2
	for action: String in input.order:
		var of := str(input.actions[action].get("mirrors", ""))
		if of != "":
			_copy[of] = action


func real(action: String) -> String:
	return str(_copy.get(action, action))


func actions_in(group: String) -> PackedStringArray:
	var out := PackedStringArray()
	for action in input.actions_in(group):
		if _copy.has(action):
			out.append(action)
	return out


func bound(action: String) -> Array:
	return inner.bound(real(action))


func name(binding: String) -> String:
	return inner.name(binding)


func add(action: String, binding: String) -> void:
	inner.add(real(action), binding)


func remove(action: String, binding: String) -> void:
	inner.remove(real(action), binding)


func reset_all() -> void:
	inner.reset_actions(PackedStringArray(_copy.values()))


func capture(menu: ControlsMenu, action: String) -> String:
	return await inner.capture(menu, real(action))
