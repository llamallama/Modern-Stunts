extends BindingSource
## Player 2's Controls pages: player 1's actions listed, each standing for its
## player 2 copy ("mirrors"), whose bindings `inner` (PlayerBindings) keeps.

var _copy := {}
var _actions: StuntsPlugin.InputApi


func _init(inner_source: BindingSource, actions: StuntsPlugin.InputApi, page_title: String) -> void:
	inner = inner_source
	_actions = actions
	title = page_title
	seat = 1
	for action: String in actions.actions_in(""):
		var of := str(actions.spec_of(action).get("mirrors", ""))
		if of != "":
			_copy[of] = action


func real(action: String) -> String:
	return str(_copy.get(action, action))


func actions_in(group: String) -> PackedStringArray:
	var out := PackedStringArray()
	for action in _actions.actions_in(group):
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
