class_name FrameRoot
extends Node3D
## A plugin frame's `root`: the 3D parent of plugin nodes, and the maker of
## the view's overlay layers, lower orders further back (views.add_overlay).

## The Control that holds the layers; the view frees it.
var _holder: Control
var _layers := {}
## The view's track decals (views.add_track_decals); null outside a race.
var decals: TrackDecals
## The view's warm-up (views.warm_up), freed once it has drawn; null for
## a root made after that.
var warm_up: ShaderWarmUp


func _init(holder: Control) -> void:
	name = "PluginNodes"
	_holder = holder


## The full-size layer of `order`, made when first asked for; null once the
## view has freed its holder.
func layer(order: int) -> Control:
	if not is_instance_valid(_holder):
		return null
	if _layers.has(order):
		return _layers[order]
	var control := Control.new()
	control.set_anchors_preset(Control.PRESET_FULL_RECT)
	control.mouse_filter = Control.MOUSE_FILTER_IGNORE
	_layers[order] = control
	_holder.add_child(control)
	var orders := _layers.keys()
	orders.sort()
	for i in orders.size():
		_holder.move_child(_layers[orders[i]], i)
	return control
