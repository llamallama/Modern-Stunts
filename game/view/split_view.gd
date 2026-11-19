class_name SplitView
extends Control
## A split screen (ViewRegistry.set_split; not in the original): the race's view (the leader, the
## player's) and a second TrackView of the same race from the second player's car (CarSim.human),
## each in a SubViewport with a world of its own filling its half of the window, above and below
## ("rows") or side by side ("columns"), a thin black line between. Game puts it where the race's
## view goes and frees it with the race. Without a second player in the race (no opponent, its car
## missing) the leader fills the window alone. No flags or env vars.

const TRACK_VIEW := preload("res://track_view.tscn")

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
	leader.split = layout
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
	second = TRACK_VIEW.instantiate()
	second.launch_flags = leader._flags()
	second.views = leader.views
	second.plugins = leader.plugins
	second.sounds = leader.sounds
	second.router = leader.router
	second.from_menu = leader.from_menu
	second.replay = leader.replay
	second.track_data = leader.track_data
	second.demo = leader.demo
	second.demo_camera = leader.demo_camera
	second.leader = leader
	second.seat = 1
	second.split = layout
	second.seat_keys = keys
	_port(1).add_child(second)
	leader.follower = second


## The leader alone in the window (no second player in this race).
func _alone() -> void:
	_halves[1].visible = false
	leader.split = ""
	leader.drive_camera.apply_view()


## The line between the halves: two pixels, more on a big window (height / 360).
func _fit() -> void:
	_box.add_theme_constant_override("separation", maxi(2, roundi(size.y / 360.0)))
