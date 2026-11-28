extends "api_group.gd"
## The feed that _input_frame passes: a device's holds, presses and pointer
## moves, owned by its plugin; it does nothing once its call returns.

var _open := true


func _init(record: PluginRecord) -> void:
	super(record, "feed")


## Holds action `action_id` for source `source` until let go; false for an
## unknown action.
func set_held(source: String, action_id: String, on: bool) -> bool:
	if _off("set_held"):
		return false
	if not _router().has_action(action_id):
		return _refuse("set_held", "no action %s" % action_id)
	_router().set_held(action_id, source, on, _id())
	return true


## Presses action `action_id` once; false for an unknown action.
func press(action_id: String) -> bool:
	if _off("press"):
		return false
	if not _router().has_action(action_id):
		return _refuse("press", "no action %s" % action_id)
	_router().press(action_id)
	return true


## Moves the mouse pointer by `by` original pixels.
func move_pointer(by: Vector2) -> void:
	if _off("move_pointer"):
		return
	_router().move_pointer(by)


## Called by the host when the _input_frame call returns.
func _close() -> void:
	_open = false


func _off(call_name: String) -> bool:
	if super(call_name):
		return true
	if _open:
		return false
	_warn(call_name, "called after _input_frame returned")
	return true


func _router() -> InputRouter:
	return _record.host.game.input
