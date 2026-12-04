extends "api_group.gd"
## The entry object's `views`: view entries, cameras, passes, pictures, models,
## nodes, warm-ups, shader globals and the race's places. Switch-off undoes all.

const RaceViewApi := preload("race_view_api.gd")

## The nodes that add_overlay, add_node and warm_up put in a view.
## Untyped, because some may be freed already.
var _nodes := []


func _init(record: PluginRecord) -> void:
	super(record, "views")
	record.add(_free_nodes)


## Entry `entry_name` (view-entries.md) made by `make`(args, below).
## Callable() takes it out. False for an unknown entry.
func set_view_entry(entry_name: String, make: Callable) -> bool:
	if _off("set_view_entry"):
		return false
	if not ViewRegistry.ENTRIES.has(entry_name):
		return _refuse("set_view_entry", "no view entry is named %s" % entry_name)
	var entry: Dictionary = ViewRegistry.ENTRIES[entry_name]
	if make.is_valid() and entry.get("race_view", false):
		make = _over_race_view(make, entry.get("indexed", false))
	return _views().replace(entry_name, make, _id())


## Camera `camera_id` after the original's four (spec keys in
## view-entries.md). False without place, or for an empty or taken id.
func add_camera(camera_id: String, spec: Dictionary) -> bool:
	if _off("add_camera"):
		return false
	if camera_id.is_empty():
		return _refuse("add_camera", "a camera id is empty")
	if _views().cameras.any(func(c: Dictionary) -> bool: return c["id"] == camera_id):
		return _refuse("add_camera", "camera %s is taken" % camera_id)
	if not (spec.get("place") is Callable):
		return _refuse("add_camera", "camera %s has no place" % camera_id)
	var camera := spec.duplicate()
	camera["id"] = camera_id
	return _views().add_camera(camera, _id())


## Full-screen shader pass `pass_id`, lower order first, in scope "race",
## "menus" or "both". False for an empty or taken id, or another scope.
func add_pass(pass_id: String, material: Material, order := 0, scope := "both") -> bool:
	if _off("add_pass"):
		return false
	if pass_id.is_empty():
		return _refuse("add_pass", "a pass id is empty")
	if _pass_owner(pass_id) != null:
		return _refuse("add_pass", "pass %s is taken" % pass_id)
	if not scope in ViewRegistry.SCOPES:
		return _refuse("add_pass", "%s is not race, menus or both" % scope)
	_views().add_pass(pass_id, material, order, _id(), scope)
	return true


## Takes out the plugin's pass `pass_id`. False when it has none.
func remove_pass(pass_id: String) -> bool:
	if _off("remove_pass"):
		return false
	if _pass_owner(pass_id) != _id():
		return _refuse("remove_pass", "this plugin has no pass %s" % pass_id)
	_views().remove_pass(pass_id)
	return true


## The game-file picture `original` drawn from `image`. Null takes it out.
## False for no picture, or an image not a whole multiple of its size.
func set_picture(original: PackedByteArray, image: Image) -> bool:
	if _off("set_picture"):
		return false
	var sprite := StuntsSprite.parse(original)
	if sprite == null or sprite.width == 0 or sprite.height == 0:
		return _refuse("set_picture", "the bytes are not a picture")
	if image != null and not ViewRegistry.picture_fits(image, sprite):
		return _refuse("set_picture", "the image is not a whole multiple of %dx%d" % [sprite.width, sprite.height])
	_views().set_picture(original, image, _id())
	return true


## Track element `element_id` drawn by `make`(info) -> Node3D. Callable()
## takes it out. False for an unknown element.
func set_element_model(element_id: int, make: Callable) -> bool:
	if _off("set_element_model"):
		return false
	if element_id < 0 or element_id >= TrackObjects.TABLE.size():
		return _refuse("set_element_model", "no track element has id %d" % element_id)
	_views().set_element_model(element_id, make, _id())
	return true


## Terrain `terrain_id` drawn by `make`(info) -> Node3D. Callable() takes it
## out. False for an unknown terrain.
func set_terrain_model(terrain_id: int, make: Callable) -> bool:
	if _off("set_terrain_model"):
		return false
	if terrain_id < 0 or terrain_id >= TrackObjects.TERRAIN.size():
		return _refuse("set_terrain_model", "no terrain has id %d" % terrain_id)
	_views().set_terrain_model(terrain_id, make, _id())
	return true


## `node` over the view of `frame`, in the layer of `order`. Freed with the
## view. False for another frame, or a node that has a parent.
func add_overlay(frame: Dictionary, node: Control, order := 0) -> bool:
	if _off("add_overlay"):
		return false
	var root := _frame_root("add_overlay", frame, node)
	if root == null:
		return false
	var layer := root.layer(order)
	if layer == null:
		return _refuse("add_overlay", "the frame's view is gone")
	return _keep(layer, node)


## `node` under the root of `frame`'s world. Freed with it. False as
## add_overlay.
func add_node(frame: Dictionary, node: Node) -> bool:
	if _off("add_node"):
		return false
	var root := _frame_root("add_node", frame, node)
	return root != null and _keep(root, node)


## `node` drawn once, unseen, as `frame`'s view loads, then freed (views.md).
## False as add_node, for a node not 3D or 2D, or once the view has loaded.
func warm_up(frame: Dictionary, node: Node) -> bool:
	if _off("warm_up"):
		return false
	var root := _frame_root("warm_up", frame, node)
	if root == null:
		return false
	if not (node is Node3D or node is CanvasItem):
		return _refuse("warm_up", "the node is neither a Node3D nor a CanvasItem")
	if not is_instance_valid(root.warm_up) or not root.warm_up.hold(node):
		return _refuse("warm_up", "the frame's view draws no more warm-ups")
	_track(node)
	return true


## Shader global `global_id` of `type` set to `value`. False for an empty or
## taken id.
func add_shader_global(global_id: String, type: RenderingServer.GlobalShaderParameterType, value: Variant) -> bool:
	if _off("add_shader_global"):
		return false
	if global_id.is_empty():
		return _refuse("add_shader_global", "a shader global id is empty")
	if not _views().add_shader_global(global_id, type, value, _id()):
		return _refuse("add_shader_global", "shader global %s is taken" % global_id)
	return true


## The plugin's shader global `global_id` set to `value`. False when it has
## none.
func set_shader_global(global_id: String, value: Variant) -> bool:
	if _off("set_shader_global") or not _owns_global("set_shader_global", global_id):
		return false
	RenderingServer.global_shader_parameter_set(global_id, value)
	return true


## Takes out the plugin's shader global. False when it has none.
func remove_shader_global(global_id: String) -> bool:
	if _off("remove_shader_global") or not _owns_global("remove_shader_global", global_id):
		return false
	_views().remove_shader_global(global_id)
	return true


## `make`(view: RaceViewApi) returns a Control that holds the race views, or
## null to leave them. Callable() lets go. False while another plugin has it.
func set_race_container(make: Callable) -> bool:
	if _off("set_race_container") or _held_by_other("set_race_container", _views().race_container, "the race container"):
		return false
	if not make.is_valid():
		return _views().set_race_container(make, _id())
	return _views().set_race_container(func(view: TrackView) -> Variant:
		return make.call(RaceViewApi.new(_record, view)), _id())


## The dashboard built from `make`() -> a Dashboard subclass. Callable() lets
## go. False while another plugin has it.
func set_dashboard_base(make: Callable) -> bool:
	if _off("set_dashboard_base") or _held_by_other("set_dashboard_base", _views().dashboard_base, "the dashboard base"):
		return false
	return _views().set_dashboard_base(make, _id())


## The dashboard picture placed by `make`(view_size) -> Rect2. Callable()
## lets go. False while another plugin has it.
func set_dashboard_place(make: Callable) -> bool:
	if _off("set_dashboard_place") or _held_by_other("set_dashboard_place", _views().dashboard_place, "the dashboard place"):
		return false
	return _views().set_dashboard_place(make, _id())


## GLSL spliced into the race's drawings (views.md). {} lets go. False for a
## bad stage, or while another plugin has it.
func set_shading(stage: Dictionary) -> bool:
	if _off("set_shading") or _held_by_other("set_shading", _views().shading, "the shading"):
		return false
	if stage.is_empty():
		_views().remove_shading(_id())
		return true
	if not (stage.get("code") is String) or not (stage.get("ground", false) is bool):
		return _refuse("set_shading", "a stage needs code (a String) and ground (a bool)")
	return _views().set_shading(stage, _id())


## `make` for an entry whose first argument is the view: it gets a
## RaceViewApi, and its `below` makes the game's object for the view given.
func _over_race_view(make: Callable, with_index: bool) -> Callable:
	if with_index:
		return func(view: TrackView, index: int, below: Callable) -> Variant:
			var base := func(given: RaceViewApi, i: int) -> Variant:
				return below.call(_track_view(given), i) if _track_view(given) != null else null
			return make.call(RaceViewApi.new(_record, view), index, base)
	return func(view: TrackView, below: Callable) -> Variant:
		var base := func(given: RaceViewApi) -> Variant:
			return below.call(_track_view(given)) if _track_view(given) != null else null
		return make.call(RaceViewApi.new(_record, view), base)


## The TrackView behind `given`, null once it is gone. Plugins never get it,
## so RaceViewApi keeps it private.
static func _track_view(given: RaceViewApi) -> TrackView:
	return given._view() if given != null else null


func _views() -> ViewRegistry:
	return _record.host.game.views


## The owner of pass `pass_id`, null when there is none.
func _pass_owner(pass_id: String) -> Variant:
	for p: Dictionary in _views().passes:
		if p["id"] == pass_id:
			return p["owner"]
	return null


func _owns_global(call_name: String, global_id: String) -> bool:
	if _views().shader_globals.get(global_id) == _id():
		return true
	return _refuse(call_name, "this plugin has no shader global %s" % global_id)


## The frame's root, null with a warning for another frame or a placed node.
func _frame_root(call_name: String, frame: Dictionary, node: Node) -> FrameRoot:
	var root: Variant = frame.get("root")
	if not is_instance_valid(root) or not (root is FrameRoot):
		_refuse(call_name, "the frame is not a view's frame")
		return null
	if node == null or node.get_parent() != null:
		_refuse(call_name, "the node is null or has a parent")
		return null
	return root


func _keep(parent: Node, node: Node) -> bool:
	parent.add_child(node)
	_track(node)
	return true


func _track(node: Node) -> void:
	_nodes = _nodes.filter(func(n: Variant) -> bool: return is_instance_valid(n))
	_nodes.append(node)


func _free_nodes() -> void:
	for node: Variant in _nodes:
		if is_instance_valid(node):
			(node as Node).queue_free()
	_nodes.clear()
