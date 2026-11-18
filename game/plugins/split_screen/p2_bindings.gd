extends RefCounted
## The split screen plugin's binding sources for the Controls pages (ControlsMenu.edit; main.gd opens
## them from its "Player 2 keys" and "Player 2 buttons" entries): player 1's Race and Cameras groups
## with player 1's actions, each standing for its player 2 copy (add_action's "mirrors", real), whose
## keys or controller buttons it shows and changes through `inner`, the keyboard's source
## (ControlsMenu.KeyBindings) or the controller plugin's (pad_bindings.gd). ControlsMenu looks for
## clashes in `inner` under the copies' own names. No flags or env vars.

var title := ""
## The source the copies' bindings are kept by.
var inner
var input: InputRouter
## Player 1's action -> player 2's copy.
var _copy := {}


func _init(inner_source, router: InputRouter, page_title: String) -> void:
	inner = inner_source
	input = router
	title = page_title
	for action: String in input.order:
		var of := str(input.actions[action].get("mirrors", ""))
		if of != "":
			_copy[of] = action


## The action an entry of these pages stands for: player 2's copy of it.
func real(action: String) -> String:
	return str(_copy.get(action, action))


## Player 1's actions of the group that have a player 2 copy.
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


## Player 2's copies back to their defaults.
func reset_all() -> void:
	inner.reset_actions(PackedStringArray(_copy.values()))


func capture(menu: ControlsMenu, action: String) -> String:
	return await inner.capture(menu, real(action))
