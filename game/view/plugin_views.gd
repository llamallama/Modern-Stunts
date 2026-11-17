class_name PluginViews
extends RefCounted
## A race's place for the plugins' drawing (not in the original): their 3D nodes (root, under the race
## scene, drawn by depth with the track and the cars), their 2D overlays (overlay(order): above the Hud,
## below the menus and the replay panel, lower order further back), and each drawn picture's read-only
## frame for the race_frame hook and the plugin cameras. Nothing is made until a plugin asks for it,
## so a race without plugins has none of it. Nothing here changes the race: the frame's values are copies.
## No flags or env vars.
##
## frame(), a read-only Dictionary for the picture being drawn (race_frame's once the picture is drawn:
## the cars' wheels, the debris and the Hud updated; a plugin camera's place() gets one made before):
##   alpha (0-1, how far from the last tick to the next), tick (state.game_frame), fps, replaying,
##   demo, followed (the car the cameras follow: 0 the player, 1 the opponent), camera (the Camera3D,
##   placed once the cameras have run), camera_mode (the original's 0-3, a plugin camera's `like`),
##   plugin_camera (its id, "" none), dashboard (shown), root (Node3D), overlay (Callable(order) ->
##   Control), cars: one read-only Dictionary per car, player first: node (its Node3D, at the drawn
##   pose), transform (Transform3D in the scene), body (its interpolated body position, car_posWorld1
##   >> 6: original units and axes), heading (radians, from the original's 1/1024 turns), speed (256
##   per mph), mph, rpm, gear, steering (the wheel, +-240, positive right), wheel_angle (the front
##   wheels' turn, radians), crash (0 running, 1 crashed, 2 in water), braking, on_ground, drawn (not
##   hidden: the car the cockpit camera sits in is not).
## The Dictionaries are read-only; camera and the cars' nodes are the live ones, to read (unproject a
## point, a node's place): moving them changes only that picture (the next places them again), never
## the race, and is the plugin's own doing.
## Sim entities and attachments (SimPlugins) whose kind gives a `node` Callable get its Node3D under
## root(), made when first seen and freed when gone: an entity at its pos, an attachment at its mount
## on its car's drawn node, each picture before race_frame.

var _view: TrackView
var host: PluginHost
var registry: ViewRegistry
var _root: Node3D
var _layer: CanvasLayer
## order -> its Control on _layer.
var _overlays := {}
var _frame := {}
var _alpha := 1.0
## Entity or attachment id -> its Node3D (sim kinds with a node).
var _sim_nodes := {}
## SimPlugins.generation when _sim_nodes were made.
var _sim_generation := -1


func _init(view: TrackView, plugin_host: PluginHost, views: ViewRegistry) -> void:
	_view = view
	host = plugin_host
	registry = views


## The plugins' 3D nodes' parent in the race scene, made when first asked for.
func root() -> Node3D:
	if _root == null:
		_root = Node3D.new()
		_root.name = "PluginNodes"
		_view.add_child(_root)
	return _root


## A full-screen Control for a plugin's 2D drawing at `order` (lower further back; all above the Hud and
## below the menus), made when first asked for.
func overlay(order := 0) -> Control:
	if _overlays.has(order):
		return _overlays[order]
	if _layer == null:
		_layer = CanvasLayer.new()
		_layer.layer = 0  # the Hud's layer, after it in the tree: above it, below the menus' (1)
		_view.add_child(_layer)
	var control := Control.new()
	control.set_anchors_preset(Control.PRESET_FULL_RECT)
	control.mouse_filter = Control.MOUSE_FILTER_IGNORE
	_overlays[order] = control
	_layer.add_child(control)
	var orders := _overlays.keys()
	orders.sort()
	for i in orders.size():
		_layer.move_child(_overlays[orders[i]], i)
	return control


## The race's scene is built: the race_scene hook.
func scene_ready() -> void:
	if host == null or not host.joined("race_scene"):
		return
	var about := {"root": root(), "camera": _view.camera, "overlay": overlay, "cars": _view.race.cars.size()}
	about.make_read_only()
	host.call_hook("race_scene", [about])


## A picture is being drawn, `alpha` of the way from the last tick to the next.
func begin(alpha: float) -> void:
	_alpha = alpha
	_frame = {}


## The picture is drawn: the race_frame hook.
func end() -> void:
	if _view.race != null and _view.race.plugins != null:
		_place_sim_nodes(_view.race.plugins)
	if host != null and host.joined("race_frame"):
		host.call_hook("race_frame", [frame()])


## The picture's read-only frame (see the header), made once per picture; with `keep` false made
## anew and not kept (a plugin camera's, before the rest of the picture is updated).
func frame(keep := true) -> Dictionary:
	if keep and not _frame.is_empty():
		return _frame
	var race := _view.race
	var cars := []
	var views: Array[CarView] = [_view.car_view]
	if _view.opponent_view != null:
		views.append(_view.opponent_view)
	for i in views.size():
		var car := race.cars[i]
		var node := views[i].node
		var car_info := {
			"node": node, "transform": node.transform if node != null else Transform3D.IDENTITY,
			"body": _view.car_body_at(i, _alpha), "heading": car.heading_units * CarWheels.UNIT,
			"speed": car.speed, "mph": car.speed / 256.0, "rpm": car.currpm, "gear": car.current_gear,
			"steering": car.steering_angle, "wheel_angle": car.front_wheel_angle / 4.0 * CarWheels.UNIT,
			"crash": car.crash_state, "braking": car.is_braking, "on_ground": car.on_ground,
			"drawn": node != null and node.visible,
		}
		car_info.make_read_only()
		cars.append(car_info)
	cars.make_read_only()
	var cam := _view.drive_camera
	var made := {
		"alpha": _alpha, "tick": race.state.game_frame, "fps": race.state.fps, "replaying": race.state.replaying,
		"demo": _view.demo, "followed": 1 if _view.followed() != _view.sim else 0, "camera": _view.camera,
		"camera_mode": race.camera.mode, "plugin_camera": cam.plugin_camera_id(), "dashboard": cam.dash_visible(),
		"root": root(), "overlay": overlay, "cars": cars,
	}
	made.make_read_only()
	if keep:
		_frame = made
	return made


## The sim entities' and attachments' nodes placed for this picture (their kinds' `node`).
func _place_sim_nodes(sp: SimPlugins) -> void:
	var race := _view.race
	if sp.generation != _sim_generation:
		# a reset or a jump back: an id may now be another thing's
		_sim_generation = sp.generation
		for id in _sim_nodes:
			(_sim_nodes[id] as Node).queue_free()
		_sim_nodes.clear()
	var seen := {}
	for e: Dictionary in race.state.entities:
		var node := _sim_node(e, sp.registry.entity_kinds.get(e["kind"], {}))
		if node != null:
			seen[e["id"]] = true
			var p: Vector3i = e["pos"]
			node.position = Vector3(p.x, p.y, -p.z) * ShapeMesh.SCALE
	var views: Array[CarView] = [_view.car_view]
	if _view.opponent_view != null:
		views.append(_view.opponent_view)
	for i in mini(views.size(), race.cars.size()):
		var car_node := views[i].node
		for a: Dictionary in race.cars[i].attachments:
			var node := _sim_node(a, sp.registry.attachment_kinds.get(a["kind"], {}))
			if node != null and car_node != null:
				seen[a["id"]] = true
				var m: Vector3i = a["mount"]
				node.transform = car_node.transform * Transform3D(Basis.IDENTITY, Vector3(m.x, m.y, -m.z) * ShapeMesh.SCALE)
				node.visible = car_node.visible
	for id in _sim_nodes.keys():
		if not seen.has(id):
			(_sim_nodes[id] as Node).queue_free()
			_sim_nodes.erase(id)


func _sim_node(thing: Dictionary, spec: Dictionary) -> Node3D:
	var id: int = thing["id"]
	if _sim_nodes.has(id):
		return _sim_nodes[id]
	var make: Variant = spec.get("node")
	if not (make is Callable) or not (make as Callable).is_valid():
		return null
	var node: Variant = (make as Callable).call(thing)
	if not (node is Node3D):
		return null
	root().add_child(node)
	_sim_nodes[id] = node
	return node
