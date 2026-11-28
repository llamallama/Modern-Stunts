extends "api_group.gd"
## One race picture, as a race container and the view entries get it. Every
## call gives its failure value, with no warning, once the picture is gone.

var _view_ref: WeakRef


func _init(record: PluginRecord, view: TrackView) -> void:
	super(record, "race_view")
	_view_ref = weakref(view)


## True when a second player drives the opponent's car.
func human_opponent() -> bool:
	var view := _view()
	if _off("human_opponent") or view == null:
		return false
	if view.race == null:
		return view.human_opponent()
	return view.race.opponent != null and view.race.opponent.human


## Puts the picture in `parent`, sharing the window; false for no parent, or
## a picture that has a place already.
func put_in(parent: Node) -> bool:
	var view := _view()
	if _off("put_in") or view == null:
		return false
	if parent == null or view.get_parent() != null:
		return _refuse("put_in", "no parent, or the picture has a place already")
	view.shares_window = true
	parent.add_child(view)
	return true


## The race from the opponent's car, drawn in `parent`; `keys` maps the
## plugin's actions to camera keys ("c" next, "d" dashboard, "t" follow).
## Null for a bad key; null on a seat view, or without an opponent (no
## warning). The result is a RaceViewApi.
func add_seat_view(parent: Node, keys: Dictionary) -> RefCounted:
	var view := _view()
	if _off("add_seat_view") or view == null:
		return null
	if parent == null:
		_refuse("add_seat_view", "no parent")
		return null
	var router: InputRouter = _record.host.game.input
	for action_id: Variant in keys:
		var action: Dictionary = router.actions.get(action_id, {})
		if str(action.get("owner", "")) != _id():
			_refuse("add_seat_view", "action %s is not this plugin's" % action_id)
			return null
		if not keys[action_id] in TrackView.CAMERA_KEYS.values():
			_refuse("add_seat_view", "%s is not a camera key" % keys[action_id])
			return null
	var seat := view.add_seat_view(1, keys.duplicate(), parent)
	return get_script().new(_record, seat) if seat != null else null


## The picture alone in the window, or sharing it: then the replay panel lies
## over the picture, not in rows below it.
func set_shares_window(on: bool) -> bool:
	var view := _view()
	if _off("set_shares_window") or view == null:
		return false
	view.shares_window = on
	view.drive_camera.apply_view()
	return true


## The camera: {mode (0 to 3), plugin_camera (its id, "" for none),
## dashboard}; empty before the race is made (no warning).
func camera() -> Dictionary:
	var view := _view()
	if _off("camera") or view == null or view.rig == null:
		return {}
	return {"mode": view.rig.mode, "plugin_camera": view.drive_camera.plugin_camera_id(),
		"dashboard": view.rig.dashboard_on}


## The camera set from camera()'s keys, a missing plugin camera giving way
## to `mode`. False for a bad mode; before the race is made (no warning).
func set_camera(camera: Dictionary) -> bool:
	var view := _view()
	if _off("set_camera") or view == null or view.rig == null:
		return false
	var mode := int(camera.get("mode", view.rig.mode))
	if mode < 0 or mode >= CameraRig.MODES:
		return _refuse("set_camera", "mode %d is not 0 to %d" % [mode, CameraRig.MODES - 1])
	view.rig.dashboard_on = bool(camera.get("dashboard", view.rig.dashboard_on))
	var index := view.drive_camera.plugin_camera_index(str(camera.get("plugin_camera", "")))
	if index >= 0:
		view.drive_camera.set_plugin_camera(index)
	else:
		view.drive_camera.set_mode(mode)
	return true


## True while the race stands still or a replay plays, when the replay
## panel's camera keys move the camera.
func panel_moves_camera() -> bool:
	var view := _view()
	if _off("panel_moves_camera") or view == null or view.race == null:
		return false
	return view.halted or view.race.state.replaying


func _view() -> TrackView:
	var view: Variant = _view_ref.get_ref()
	return view if is_instance_valid(view) else null
