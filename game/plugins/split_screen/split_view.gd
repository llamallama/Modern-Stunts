extends Control
## Split screen's race container: the player's view and the human opponent's
## seat view side by side, each in its own-world SubViewport.

var leader: StuntsPlugin.RaceViewApi
var second: StuntsPlugin.RaceViewApi
var keys := {}
var _box: HBoxContainer
var _halves: Array[SubViewportContainer] = []
## False when the leader's picture refused its place.
var placed := false


func _init(view: StuntsPlugin.RaceViewApi, seat_keys: Dictionary) -> void:
	leader = view
	keys = seat_keys
	name = "SplitView"
	set_anchors_preset(Control.PRESET_FULL_RECT)
	mouse_filter = Control.MOUSE_FILTER_IGNORE
	var back := ColorRect.new()
	back.color = Color.BLACK
	back.set_anchors_preset(Control.PRESET_FULL_RECT)
	back.mouse_filter = Control.MOUSE_FILTER_IGNORE
	add_child(back)
	_box = HBoxContainer.new()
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
	placed = leader.put_in(_port(0))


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
	if leader.human_opponent():
		second = leader.add_seat_view(_port(1), keys)
	if second == null:
		_alone()


func _alone() -> void:
	_halves[1].visible = false
	leader.set_shares_window(false)


## The replay panel's camera keys: both halves get the leader's camera.
func same_camera() -> void:
	var camera := leader.camera()
	if second != null and not camera.is_empty():
		second.set_camera(camera)


## The line between the halves: at least 2 px, height / 360.
func _fit() -> void:
	_box.add_theme_constant_override("separation", maxi(2, roundi(size.y / 360.0)))
