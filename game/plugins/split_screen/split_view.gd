extends Control
## The split screen plugin's race container (StuntsPlugin.set_race_container; not in the original): the
## race's view (the leader, the player's) and its seat view (TrackView.add_seat_view) from the second
## player's car (CarSim.human), each in a SubViewport with a world of its own filling its half of the
## window, above and below ("rows") or side by side ("columns"), a thin black line between. Game puts
## it where the race's view goes and frees it with the race. Without a second player in the race (no
## opponent, its car missing) the leader fills the window alone. No flags or env vars.

var leader: TrackView
var second: TrackView
var layout := "rows"
## The second view's camera actions (TrackView.seat_keys).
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


## The leader alone in the window (no second player in this race).
func _alone() -> void:
	_halves[1].visible = false
	leader.shares_window = false
	leader.drive_camera.apply_view()


## The replay panel's camera keys: the second view takes the leader's camera mode and dashboard, so
## both halves show the same camera, each on its own car.
func same_camera() -> void:
	if second != null and is_instance_valid(second) and second.rig != null and leader.rig != null:
		second.rig.dashboard_on = leader.rig.dashboard_on
		second.drive_camera.set_mode(leader.rig.mode)


## The line between the halves: two pixels, more on a big window (height / 360).
func _fit() -> void:
	_box.add_theme_constant_override("separation", maxi(2, roundi(size.y / 360.0)))
