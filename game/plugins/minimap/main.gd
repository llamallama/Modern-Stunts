extends StuntsPlugin
## Minimap plugin: a corner map per seat view with the path, both cars and,
## when lost, the next tile (options corner, size, turn, opponent, assist).

const ORDER := 10

var _maps: Array = [null, null]
var _shape_path: Array
var _shape: Dictionary
var _options := {}


func _plugin_loaded() -> void:
	_read_options()


func _option_changed(plugin_id: String, _key: String, _value: Variant) -> void:
	if plugin_id == info.id:
		_read_options()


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
	var layer: Control = (frame["overlay"] as Callable).call(ORDER)
	if not is_instance_valid(_maps[i]) or _maps[i].get_parent() != layer:
		_drop(i)
		_maps[i] = (load(path("map_view.gd")) as GDScript).new()
		layer.add_child(_maps[i])
	if not is_same(frame["path"], _shape_path):
		_shape_path = frame["path"]
		_shape = (load(path("track_shape.gd")) as GDScript).build(_shape_path)
	_maps[i].visible = true
	_maps[i].show_frame(frame, _shape, _options)


func _drop(i: int) -> void:
	if is_instance_valid(_maps[i]):
		_maps[i].queue_free()
	_maps[i] = null


func _read_options() -> void:
	for key in ["corner", "size", "turn", "opponent", "assist"]:
		_options[key] = get_option(key)
