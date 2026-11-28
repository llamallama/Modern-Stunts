extends StuntsPlugin
## Minimap plugin: a corner map per seat view with the path, both cars and,
## when lost, the next tile (options corner, size, turn, opponent, assist).

const ORDER := 10
const OPTIONS := ["corner", "size", "turn", "opponent", "assist"]

var _map_view: GDScript
var _track_shape: GDScript
var _maps: Array = [null, null]
var _view_roots: Array[int] = [0, 0]
var _shape_path: Array
var _shape: Dictionary


func _plugin_loaded() -> void:
	_map_view = files.load_script("map_view.gd")
	_track_shape = files.load_script("track_shape.gd")
	if _map_view == null or _track_shape == null:
		fail("its scripts did not load")


func _plugin_unloading() -> void:
	for i in _maps.size():
		_drop(i)


func _race_frame(frame: Dictionary) -> void:
	_draw(0, frame)


func _seat_frame(frame: Dictionary) -> void:
	_draw(1, frame)


func _draw(i: int, frame: Dictionary) -> void:
	if frame["demo"] or frame["replaying"] or (frame["path"] as Array).is_empty():
		if is_instance_valid(_maps[i]):
			_maps[i].visible = false
		return
	var root_id := (frame["root"] as Node).get_instance_id()
	if not is_instance_valid(_maps[i]) or _view_roots[i] != root_id:
		_drop(i)
		var map: Control = _map_view.new()
		if not views.add_overlay(frame, map, ORDER):
			map.free()
			return
		_maps[i] = map
		_view_roots[i] = root_id
	if not is_same(frame["path"], _shape_path):
		_shape_path = frame["path"]
		_shape = _track_shape.build(_shape_path)
	_maps[i].visible = true
	_maps[i].show_frame(frame, _shape, _options())


func _drop(i: int) -> void:
	if is_instance_valid(_maps[i]):
		_maps[i].queue_free()
	_maps[i] = null


func _options() -> Dictionary:
	var options := {}
	for key: String in OPTIONS:
		options[key] = settings.value(key)
	return options
