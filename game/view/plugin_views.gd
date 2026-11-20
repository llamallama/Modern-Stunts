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
##   alpha (0-1, how far from the last tick to the next), tick (state.game_frame), time (the race's
##   clock at this picture, in seconds: (tick - 1 + alpha) / fps, never the wall clock: it stands
##   while the race stands, holds until it is passed when a stopped race moves again (the picture
##   drawn last stood at alpha 1, the next starts near 0) and goes back with a replay's jump), fps,
##   replaying,
##   demo, seat (the view: 0, or 1 a seat view's (TrackView.add_seat_view), whose pictures go to seat_frame
##   instead of race_frame), followed (the car the cameras follow: 0 the player, 1 the opponent), camera (the Camera3D,
##   placed once the cameras have run), camera_mode (the original's 0-3, a plugin camera's `like`),
##   plugin_camera (its id, "" none), dashboard (shown), root (Node3D), overlay (Callable(order) ->
##   Control), cars: one read-only Dictionary per car, player first: node (its Node3D, at the drawn
##   pose), transform (Transform3D in the scene), body (its interpolated body position, car_posWorld1
##   >> 6: original units and axes), heading (radians, from the original's 1/1024 turns), speed (256
##   per mph), mph, rpm, gear, steering (the wheel, +-240, positive right), wheel_angle (the front
##   wheels' turn, radians), crash (0 running, 1 crashed, 2 in water), braking, on_ground, drawn (not
##   hidden: the car the cockpit camera sits in is not), wheels (the four drawn wheels' centres in the
##   scene, the front two first, as the car's shape orders them, steering and suspension included),
##   wheel_contacts (where each touches the ground: its centre less its radius along the car's down),
##   wheel_radius (scene units), rear (the middle of the car's back, at the rear wheels' height; the
##   lowest z of its shape), front (the same at the nose); the wheels empty and rear and front the
##   car's origin for a shape without the original's 24 wheel vertices.
##   steering_wheel: the cockpit dashboard's wheel for the player's car, {} without a dashboard:
##   centre (often below the picture: a big wheel shows only its top), hub (the centre, or the
##   picture's bottom row under it when it is below), mark (the steering mark now; all Vector2 in
##   window pixels), radius (Vector2: the wheel's half width and half height in window pixels, an
##   original pixel not being square), shown
##   (the dashboard is drawn this picture) and original (the centre in the 320x200 picture;
##   Dashboard.wheel_centre).
## View notifications (CALL hooks, a read-only Dictionary each): camera_changed (a picture's
## camera_mode, plugin_camera, followed or dashboard differs from the picture before; not for the
## first: mode, plugin_camera, followed, dashboard and the old ones as from_mode ...), race_pause
## (the race stands still or moves again: paused, tick, replaying; it stands while the drive has
## left (its end, Esc to the replay panel), a full replay buffer asks, or a replay is stopped) and
## replay_jump (the replay panel or View Replay put the race's state at another tick, back or, from
## a later saved copy, forward past ticks not run: from, to (the tick put back to, not the panel's
## target, which the next ticks run on to), restart (to 0)), each once the race's state says so, before the next picture's race_frame.
## The Dictionaries are read-only; camera and the cars' nodes are the live ones, to read (unproject a
## point, a node's place): moving them changes only that picture (the next places them again), never
## the race, and is the plugin's own doing.
## Sim entities and attachments (SimPlugins) whose kind gives a `node` Callable get its Node3D under
## root(), made when first seen and freed when gone: an entity at its pos, an attachment at its mount
## on its car's drawn node, each picture before race_frame; then the kind's `update` Callable (entity,
## node, frame) with a read-only copy, to fade or shrink the node by its data. The frame has them
## too: entities (read-only copies of RaceState.entities, each with node: its Node3D or null) and
## attachments (each car's, with car: 0 the player, 1 the opponent, and node); empty without plugins.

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
## The last picture's camera (camera_changed), [] before the first.
var _camera: Array = []
## The last kept frame's time (frame's time never goes back by less than a tick but at a jump), -1
## after a jump.
var _time := -1.0
## The race stood still at the last watch (race_pause).
var _paused := false
## Car view -> [the shape's lowest z, its highest z] (original units).
var _ends := {}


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
	if host == null or _view.seat != 0 or not host.joined("race_scene"):
		return
	var about := {"root": root(), "camera": _view.camera, "overlay": overlay, "cars": _view.race.cars.size()}
	about.make_read_only()
	host.call_hook("race_scene", [about])


## A picture is being drawn, `alpha` of the way from the last tick to the next.
func begin(alpha: float) -> void:
	_alpha = alpha
	_frame = {}


## The picture is drawn: camera_changed when it did, then the race_frame hook; a seat view
## (seat 1, TrackView.add_seat_view) only the seat_frame hook.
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
		var race := _view.race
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


## Each frame of the race (TrackView._process, a stopped race too): race_pause when the race began or
## stopped standing still.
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


## The race's state put from tick `from` to tick `to` (TrackView.replay_restore): replay_jump.
func jumped(from: int, to: int) -> void:
	_time = -1.0
	if host == null or _view.seat != 0 or not host.joined("replay_jump"):
		return
	var about := {"from": from, "to": to, "restart": to == 0}
	about.make_read_only()
	host.call_hook("replay_jump", [about])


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
		var pose := node.transform if node != null else Transform3D.IDENTITY
		var car_info := {
			"node": node, "transform": pose,
			"body": _view.car_body_at(i, _alpha), "heading": car.heading_units * CarWheels.UNIT,
			"speed": car.speed, "mph": car.speed / 256.0, "rpm": car.currpm, "gear": car.current_gear,
			"steering": car.steering_angle, "wheel_angle": car.front_wheel_angle / 4.0 * CarWheels.UNIT,
			"crash": car.crash_state, "braking": car.is_braking, "on_ground": car.on_ground,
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
		time = _time  # a stopped race's last picture stood at alpha 1, its first moving one near 0
	if keep:
		_time = time
	var made := {
		"alpha": _alpha, "tick": race.state.game_frame, "fps": fps,
		"time": time, "replaying": race.state.replaying,
		"demo": _view.demo, "seat": _view.seat, "followed": _view.followed_index(), "camera": _view.camera,
		"camera_mode": _view.rig.mode, "plugin_camera": cam.plugin_camera_id(), "dashboard": cam.dash_visible(),
		"root": root(), "overlay": overlay, "cars": cars, "steering_wheel": _steering_wheel(),
	}
	var sim_lists := _sim_lists()
	made["entities"] = sim_lists[0]
	made["attachments"] = sim_lists[1]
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
			if is_instance_valid(_sim_nodes[id]):
				(_sim_nodes[id] as Node).queue_free()
		_sim_nodes.clear()
	var seen := {}
	var updates := []
	for e: Dictionary in race.state.entities:
		var node := _sim_node(e, sp.registry.entity_kinds.get(e["kind"], {}))
		if node != null:
			seen[e["id"]] = true
			var p: Vector3i = e["pos"]
			node.position = Vector3(p.x, p.y, -p.z) * ShapeMesh.SCALE
			_pending_update(updates, e, node, sp.registry.entity_kinds.get(e["kind"], {}))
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
				_pending_update(updates, a, node, sp.registry.attachment_kinds.get(a["kind"], {}))
	for id in _sim_nodes.keys():
		if not seen.has(id):
			if is_instance_valid(_sim_nodes[id]):
				(_sim_nodes[id] as Node).queue_free()
			_sim_nodes.erase(id)
	if not updates.is_empty():
		var made := frame()  # once every node is there, so the frame's entities have theirs
		for u: Array in updates:
			(u[0] as Callable).call(u[1], u[2], made)


## The kind's update callable for a placed node, with a read-only copy of the thing, kept for the
## end of _place_sim_nodes.
static func _pending_update(updates: Array, thing: Dictionary, node: Node3D, spec: Dictionary) -> void:
	var fn: Variant = spec.get("update")
	if fn is Callable and (fn as Callable).is_valid():
		var copy := thing.duplicate(true)
		copy.make_read_only()
		updates.append([fn, copy, node])


## The frame's entities and attachments: read-only copies with their nodes ([[], []] without plugins).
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
		_sim_nodes.erase(id)  # the plugin freed its node: a new one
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


## The drawn wheels, their ground contacts and radius, the rear and the front of car view `view` at
## `pose` (frame's cars).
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


## The cockpit's steering wheel on screen (frame's steering_wheel), {} without a dashboard.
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
