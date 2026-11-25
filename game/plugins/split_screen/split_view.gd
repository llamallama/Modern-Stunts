extends Control
## Split screen's race container: the player's view and the human opponent's
## seat view, each in its own-world SubViewport, as "rows" or "columns".

var leader: TrackView
var second: TrackView
var layout := "rows"
var keys := {}
var _box: BoxContainer
var _halves: Array[SubViewportContainer] = []


func _init(view: TrackView, split_layout: String, seat_keys: Dictionary) -> void:
	leader = view
	layout = split_layout
	keys = seat_keys
	name = "SplitView"
	set_anchors_preset(Control.PRESET_FULL_RECT)
	mouse_filter = Control.MOUSE_FILTER_IGNORE
	var back := ColorRect.new()
	back.color = Color.BLACK
	back.set_anchors_preset(Control.PRESET_FULL_RECT)
	back.mouse_filter = Control.MOUSE_FILTER_IGNORE
	add_child(back)
	_box = VBoxContainer.new() if layout == "rows" else HBoxContainer.new()
	_box.set_anchors_preset(Control.PRESET_FULL_RECT)
	_box.mouse_filter = Control.MOUSE_FILTER_IGNORE
	add_child(_box)
	for i in 2:
		var half := SubViewportContainer.new()
		half.stretch = true
		half.size_flags_horizontal = Control.SIZE_EXPAND_FILL
		half.size_flags_vertical = Control.SIZE_EXPAND_FILL
		var port := SubViewport.new()
		port.own_world_3d = true
		port.handle_input_locally = false
		half.add_child(port)
		_box.add_child(half)
		_halves.append(half)
	leader.shares_window = true
	_port(0).add_child(leader)


func _port(i: int) -> SubViewport:
	return _halves[i].get_child(0) as SubViewport


func _ready() -> void:
	var root := get_viewport()
	for i in 2:
		_port(i).msaa_3d = root.msaa_3d
		_port(i).screen_space_aa = root.screen_space_aa
		_port(i).canvas_item_default_texture_filter = root.canvas_item_default_texture_filter
	resized.connect(_fit)
	_fit()
	var race := leader.race
	if race == null or race.opponent == null or not race.opponent.human:
		_alone()
		return
	second = leader.add_seat_view(1, keys, _port(1))
	if second == null:
		_alone()


func _alone() -> void:
	_halves[1].visible = false
	leader.shares_window = false
	leader.drive_camera.apply_view()


## The replay panel's camera keys: both halves get the leader's camera.
func same_camera() -> void:
	if second != null and is_instance_valid(second) and second.rig != null and leader.rig != null:
		second.rig.dashboard_on = leader.rig.dashboard_on
		var plugin_camera := second.drive_camera.plugin_camera_index(leader.drive_camera.plugin_camera_id())
		if plugin_camera >= 0:
			second.drive_camera.set_plugin_camera(plugin_camera)
		else:
			second.drive_camera.set_mode(leader.rig.mode)


## The line between the halves: at least 2 px, height / 360.
func _fit() -> void:
	_box.add_theme_constant_override("separation", maxi(2, roundi(size.y / 360.0)))
