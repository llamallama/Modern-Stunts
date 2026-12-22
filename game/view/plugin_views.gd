class_name PluginViews
extends RefCounted
## A race's drawing place for plugins: root() with its overlay layers, the
## read-only frame and the view hooks, made only when asked for (views.md).

var _view: TrackView
var host: PluginHost
var registry: ViewRegistry
var _root: FrameRoot
const _NO_PATH: Array[Dictionary] = []
var _frame := {}
var _alpha := 1.0
## Entity or attachment id -> its Node3D.
var _sim_nodes := {}
## SimPlugins.generation when _sim_nodes were made.
var _sim_generation := -1
## For camera_changed; [] before the first picture.
var _camera: Array = []
## The last kept frame's time, -1 after a jump.
var _time := -1.0
var _paused := false
var _track_drawings := []
## Car view -> [the shape's lowest z, highest z], original units.
var _ends := {}


func _init(view: TrackView, plugin_host: PluginHost, views: ViewRegistry) -> void:
	_view = view
	host = plugin_host
	registry = views


func root() -> FrameRoot:
	if _root == null:
		var layer := CanvasLayer.new()
		layer.layer = 0  # the Hud's, after it in the tree; the menus' is 1
		_view.add_child(layer)
		var holder := Control.new()
		holder.set_anchors_preset(Control.PRESET_FULL_RECT)
		holder.mouse_filter = Control.MOUSE_FILTER_IGNORE
		layer.add_child(holder)
		_root = FrameRoot.new(holder)
		_root.decals = _view.scenery.decals if _view.scenery != null else null
		if is_instance_valid(_view.warm_up):
			_root.warm_up = _view.warm_up
		_view.add_child(_root)
	return _root


func scene_ready() -> void:
	if host == null or _view.seat != 0 or not host.joined("race_scene"):
		return
	var about := {"root": root(), "camera": _view.camera, "cars": _view.race.cars.size()}
	about.make_read_only()
	host.call_hook("race_scene", [about])


func begin(alpha: float) -> void:
	_alpha = alpha
	_frame = {}


## A seat view gets only seat_frame.
func end() -> void:
	if _view.race != null and _view.race.plugins != null:
		_place_sim_nodes(_view.race.plugins)
	if host == null:
		return
	if _view.seat != 0:
		if host.joined("seat_frame"):
			host.call_hook("seat_frame", [frame()])
		return
	if host.joined("camera_changed"):
		var now := [_view.rig.mode, _view.drive_camera.plugin_camera_id(), 1 if _view.followed() != _view.sim else 0, _view.drive_camera.dash_visible()]
		if not _camera.is_empty() and now != _camera:
			var about := {"mode": now[0], "plugin_camera": now[1], "followed": now[2], "dashboard": now[3],
				"from_mode": _camera[0], "from_plugin_camera": _camera[1], "from_followed": _camera[2], "from_dashboard": _camera[3]}
			about.make_read_only()
			_camera = now
			host.call_hook("camera_changed", [about])
		_camera = now
	if host.joined("race_frame"):
		host.call_hook("race_frame", [frame()])


## Every frame, a stopped race's too.
func watch() -> void:
	if host == null or _view.seat != 0 or _view.race == null or not host.joined("race_pause"):
		return
	var state := _view.race.state
	var paused := _view.halted or (state.replaying and _view.replay_stopped)
	if paused == _paused:
		return
	_paused = paused
	var about := {"paused": paused, "tick": state.game_frame, "replaying": state.replaying}
	about.make_read_only()
	host.call_hook("race_pause", [about])


func jumped(from: int, to: int) -> void:
	_time = -1.0
	if host == null or _view.seat != 0 or not host.joined("replay_jump"):
		return
	var about := {"from": from, "to": to, "restart": to == 0}
	about.make_read_only()
	host.call_hook("replay_jump", [about])


## Read-only copies of TrackScenery.drawings with their shapes, made once.
## A seat view hands out its leader's, so one race has one array.
func track_drawings() -> Array:
	if _view.leader != null:
		return _view.leader.plugin_views.track_drawings()
	if _track_drawings.is_empty():
		for drawing: Dictionary in _view.scenery.drawings():
			drawing["shape"] = _view.data.shapes.get(drawing["shape_name"])
			drawing.make_read_only()
			_track_drawings.append(drawing)
		_track_drawings.make_read_only()
	return _track_drawings


## The original's drawings of a tile's element and overlay, each as a
## read-only {transform, shape_name, paint, shape}; rows count from the south.
func tile_drawings(col: int, row: int) -> Array:
	var out := []
	for drawing: Dictionary in _view.scenery.tile_drawings(col, row):
		var copy := drawing.duplicate()
		copy["shape"] = _view.data.shapes.get(drawing["shape_name"])
		copy.make_read_only()
		out.append(copy)
	out.make_read_only()
	return out


## The height of the ground or road under `at`, both in Godot units; the
## original's probe without plugin code (SimPlugins.surface_at, hooks false).
func ground(at: Vector3) -> float:
	if _view.race == null:
		return 0.0
	var pos := Vector3i((Vector3(at.x, at.y, -at.z) / ShapeMesh.SCALE).round())
	return float(SimPlugins.surface_at(_view.race, pos, false)["height"]) * ShapeMesh.SCALE


## Made once per picture; `keep` false makes a fresh one, for a plugin camera
## before the rest of the picture is updated.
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
		var pose := node.transform if node != null else Transform3D.IDENTITY
		var car_info := {
			"node": node, "transform": pose,
			"piece": car.path_piece(), "next_piece": car.next_path_piece(),
			"arrow": car.arrow(), "going_back": car.going_back(),
			"body": _view.car_body_at(i, _alpha), "heading": car.heading_units * CarWheels.UNIT,
			"speed": car.speed, "mph": car.speed / 256.0, "rpm": car.currpm, "gear": car.current_gear,
			"steering": car.steering_angle, "wheel_angle": car.front_wheel_angle / 4.0 * CarWheels.UNIT,
			"crash": car.crash_state, "braking": car.is_braking, "on_ground": car.on_ground,
			"respawned": car.respawn_tick,
			"drawn": node != null and node.visible,
		}
		car_info.merge(_wheels(views[i], pose))
		car_info.make_read_only()
		cars.append(car_info)
	cars.make_read_only()
	var cam := _view.drive_camera
	var fps := race.state.fps
	var time := maxf(0.0, race.state.game_frame - 1 + _alpha) / fps
	if time < _time and _time - time < 1.0 / fps:
		time = _time  # a restarted race's first picture is near alpha 0, its last stood at 1
	if keep:
		_time = time
	var moving := _view.moving_drawings()
	moving.make_read_only()
	var signs_standing := _view.scenery.signs_standing()
	signs_standing.make_read_only()
	var made := {
		"alpha": _alpha, "tick": race.state.game_frame, "fps": fps,
		"time": time, "replaying": race.state.replaying,
		"demo": _view.demo, "seat": _view.seat, "followed": _view.followed_index(), "camera": _view.camera,
		"camera_mode": _view.rig.mode, "plugin_camera": cam.plugin_camera_id(), "dashboard": cam.dash_visible(),
		"path": race.map.path if race.map != null else _NO_PATH,
		"root": root(), "tile_drawings": tile_drawings, "ground": ground, "fresh": _view.drive_camera.fresh, "cars": cars, "moving": moving, "track_changes": _view.scenery.changes, "track_drawings": track_drawings(), "signs_standing": signs_standing, "animated_paint": _view.scenery.shown_paint, "palette": _view.data.palette, "steering_wheel": _steering_wheel(),
		"dashboard_picture": _dashboard_picture(), "gear_box": _gear_box(),
	}
	var sim_lists := _sim_lists()
	made["entities"] = sim_lists[0]
	made["attachments"] = sim_lists[1]
	made.make_read_only()
	if keep:
		_frame = made
	return made


## A copy of the dashboard's picture, so a plugin cannot draw on the game's.
func _dashboard_picture() -> Image:
	var dash := _view.dashboard
	return dash.image.duplicate() as Image if dash != null and dash.image != null else null


## True while the gear box is drawn over the dashboard picture.
func _gear_box() -> bool:
	var car := _view.sim
	return car != null and Dashboard.gear_box_shown(car.changing_gear, car.gear_timer)


func _place_sim_nodes(sp: SimPlugins) -> void:
	var race := _view.race
	if sp.generation != _sim_generation:
		# a reset or a jump back: an id may now be another thing's
		_sim_generation = sp.generation
		for id in _sim_nodes:
			if is_instance_valid(_sim_nodes[id]):
				(_sim_nodes[id] as Node).queue_free()
		_sim_nodes.clear()
	var seen := {}
	var updates := []
	for e: Dictionary in race.state.entities:
		var node := _sim_node(e, sp.entity_kinds.get(e["kind"], {}))
		if node != null:
			seen[e["id"]] = true
			var p: Vector3i = e["pos"]
			node.position = Vector3(p.x, p.y, -p.z) * ShapeMesh.SCALE
			_pending_update(updates, e, node, sp.entity_kinds.get(e["kind"], {}))
	var views: Array[CarView] = [_view.car_view]
	if _view.opponent_view != null:
		views.append(_view.opponent_view)
	for i in mini(views.size(), race.cars.size()):
		var car_node := views[i].node
		for a: Dictionary in race.cars[i].attachments:
			var node := _sim_node(a, sp.attachment_kinds.get(a["kind"], {}))
			if node != null and car_node != null:
				seen[a["id"]] = true
				var m: Vector3i = a["mount"]
				node.transform = car_node.transform * Transform3D(Basis.IDENTITY, Vector3(m.x, m.y, -m.z) * ShapeMesh.SCALE)
				node.visible = car_node.visible
				_pending_update(updates, a, node, sp.attachment_kinds.get(a["kind"], {}))
	for id in _sim_nodes.keys():
		if not seen.has(id):
			if is_instance_valid(_sim_nodes[id]):
				(_sim_nodes[id] as Node).queue_free()
			_sim_nodes.erase(id)
	if not updates.is_empty():
		var made := frame()  # once every node exists, for the frame's entities
		for u: Array in updates:
			(u[0] as Callable).call(u[1], u[2], made)


## Queued for the end of _place_sim_nodes, with a read-only copy.
static func _pending_update(updates: Array, thing: Dictionary, node: Node3D, spec: Dictionary) -> void:
	var fn: Variant = spec.get("update")
	if fn is Callable and (fn as Callable).is_valid():
		var copy := thing.duplicate(true)
		copy.make_read_only()
		updates.append([fn, copy, node])


func _sim_lists() -> Array:
	var race := _view.race
	var entities := []
	var attachments := []
	if race.plugins != null:
		for e: Dictionary in race.state.entities:
			var copy := e.duplicate(true)
			copy["node"] = _sim_nodes.get(e["id"])
			copy.make_read_only()
			entities.append(copy)
		for i in race.cars.size():
			for a: Dictionary in race.cars[i].attachments:
				var copy := a.duplicate(true)
				copy["car"] = i
				copy["node"] = _sim_nodes.get(a["id"])
				copy.make_read_only()
				attachments.append(copy)
	entities.make_read_only()
	attachments.make_read_only()
	return [entities, attachments]


func _sim_node(thing: Dictionary, spec: Dictionary) -> Node3D:
	var id: int = thing["id"]
	if _sim_nodes.has(id):
		if is_instance_valid(_sim_nodes[id]):
			return _sim_nodes[id]
		_sim_nodes.erase(id)  # the plugin freed it
	var make: Variant = spec.get("node")
	if not (make is Callable) or not (make as Callable).is_valid():
		return null
	var node: Variant = (make as Callable).call(thing)
	if not (node is Node3D):
		if node is Node and is_instance_valid(node) and (node as Node).get_parent() == null:
			(node as Node).queue_free()  # not placeable, and nothing else holds it
		return null
	root().add_child(node)
	_sim_nodes[id] = node
	return node


## Empty wheels, and rear and front at the origin, without 24 wheel vertices.
## rear/front: the shape's lowest/highest z at the wheels' height.
func _wheels(view: CarView, pose: Transform3D) -> Dictionary:
	var shape := view.shape
	var wheels := PackedVector3Array()
	var contacts := PackedVector3Array()
	var out := {"wheels": wheels, "wheel_contacts": contacts, "wheel_radius": 0.0, "rear": pose.origin, "front": pose.origin}
	const FIRST := CarWheelShape.FIRST_VERT
	const PER := CarWheelShape.VERTS_PER_WHEEL
	if shape == null or shape.verts.size() < FIRST + CarWheelShape.TOTAL_VERTS:
		return out
	if not _ends.has(view):
		var lo := INF
		var hi := -INF
		for v in shape.verts:
			lo = minf(lo, v.z)
			hi = maxf(hi, v.z)
		_ends[view] = [lo, hi]
	var down := -pose.basis.y.normalized()
	var radius := 0.0
	var heights := [0.0, 0.0]
	for w in CarWheelShape.WHEELS:
		var a := shape.verts[FIRST + w * PER]
		var centre := (a + shape.verts[FIRST + w * PER + 3]) / 2.0
		var r := (shape.verts[FIRST + w * PER + 1] - a).length() * ShapeMesh.SCALE
		radius = maxf(radius, r)
		heights[0 if w < 2 else 1] += centre.y / 2.0
		var at := pose * (Vector3(centre.x, centre.y, -centre.z) * ShapeMesh.SCALE)
		wheels.append(at)
		contacts.append(at + down * r)
	var ends: Array = _ends[view]
	out["wheel_radius"] = radius
	out["rear"] = pose * (Vector3(0.0, heights[1], -float(ends[0])) * ShapeMesh.SCALE)
	out["front"] = pose * (Vector3(0.0, heights[0], -float(ends[1])) * ShapeMesh.SCALE)
	return out


## Window pixels; hub is the centre clamped to the picture's bottom row.
func _steering_wheel() -> Dictionary:
	var dash := _view.dashboard
	if dash == null or dash.car == null or dash.car.steering_dots.size() < 2:
		return {}
	var rect := ViewRegistry.original_rect(_view.get_viewport().get_visible_rect().size)
	var px := rect.size / Vector2(Dashboard.WIDTH, Dashboard.HEIGHT)
	var centre := dash.wheel_centre()
	var top := Vector2(dash.car.steering_dots[0], dash.car.steering_dots[1])
	var hub := Vector2(centre.x, minf(centre.y, Dashboard.HEIGHT - 1))
	var wheel := {
		"centre": rect.position + centre * px, "hub": rect.position + hub * px, "mark": rect.position + Vector2(dash.mark_at(_view.sim.steering_angle)) * px,
		"radius": (top - centre).length() * px, "shown": _view.drive_camera.dash_visible(), "original": centre,
	}
	wheel.make_read_only()
	return wheel
