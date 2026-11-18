extends RefCounted
## The split screen plugin's binding source for the Controls pages (ControlsMenu.edit; main.gd opens it
## from its "Player 2 buttons" entry): player 1's Race and Cameras groups with player 1's actions, each
## standing for its player 2 copy (add_action's "mirrors"), whose controller buttons it shows and changes
## through the controller plugin's own source (pad_bindings.gd, `inner`). No flags or env vars.

var title := "Player 2 buttons"
## The controller plugin's binding source.
var inner
var input: InputRouter
## Player 1's action -> player 2's copy.
var _copy := {}


func _init(controller_source, router: InputRouter) -> void:
	inner = controller_source
	input = router
	for action: String in input.order:
		var of := str(input.actions[action].get("mirrors", ""))
		if of != "":
			_copy[of] = action


func _p2(action: String) -> String:
	return str(_copy.get(action, action))


## Player 1's actions of the group that have a player 2 copy.
func actions_in(group: String) -> PackedStringArray:
	var out := PackedStringArray()
	for action in input.actions_in(group):
		if _copy.has(action):
			out.append(action)
	return out


func bound(action: String) -> Array:
	return inner.bound(_p2(action))


func name(binding: String) -> String:
	return inner.name(binding)


func add(action: String, binding: String) -> void:
	inner.add(_p2(action), binding)


func remove(action: String, binding: String) -> void:
	inner.remove(_p2(action), binding)


## Player 2's copies back to their default buttons.
func reset_all() -> void:
	inner.plugin.reset_bindings(PackedStringArray(_copy.values()))


func capture(menu: ControlsMenu, action: String) -> String:
	return await inner.capture(menu, _p2(action))


## A clash as the controller plugin finds it between the copies; a copy itself is passed over, as it
## stands for player 1's action here (named once).
func clashes(a: String, b: String) -> bool:
	if str(input.actions.get(b, {}).get("mirrors", "")) != "":
		return false
	return inner.clashes(_p2(a), _p2(b))
