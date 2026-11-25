extends RefCounted
## One race view's maps of what moves: each car's, and the crash pieces',
## start truck's and animated elements', fitted to them each picture.

## Design choice: a map is drawn again when its texels should be this many
## times finer or coarser.
const REFIT := 1.3
## Design choice: a moving drawing's map side in texels, at least and at most.
const FITTED_MIN_SIDE := 32
const FITTED_MAX_SIDE := 2048
## A map's camera starts and ends this far (world units) past what it draws,
## so nothing lies on its near or far plane.
const DEPTH_MARGIN := 1.0

var _stage: GDScript
var _seat := 0
var _parent: Node
var _world: World3D
## The cars' maps, then the map of the other moving drawings.
var _fitted: Array = []
var _to_sun: Vector3
var _shadow_map: GDScript
## The corners of the box around the track's drawings.
var _box := PackedVector3Array()


func _init(stage: GDScript, shadow_map: GDScript, frame: Dictionary) -> void:
	_stage = stage
	_shadow_map = shadow_map
	_seat = frame["seat"]
	_to_sun = stage.to_sun()
	_parent = frame["root"]
	var camera: Camera3D = frame["camera"]
	_world = camera.get_world_3d()
	for i in _stage.CARS:
		_fitted.append(_shadow_map.new(_stage.car_name(_seat, i), _parent, _world, ViewRegistry.LAYER_CAR + i))
	_fitted.append(_shadow_map.new(_stage.moving_name(_seat), _parent, _world, ViewRegistry.LAYER_MOVING))
	_box = _track_box(frame["track_drawings"])
	var depth := _sun_span(_box)
	RenderingServer.global_shader_parameter_set(_stage.depth_name(_seat), Vector2(depth.x, depth.y - depth.x))


func update(frame: Dictionary) -> void:
	var camera: Camera3D = frame["camera"]
	var cars: Array = frame["cars"]
	for i in _stage.CARS:
		var car: Dictionary = cars[i] if i < cars.size() else {}
		var drawn: bool = not car.is_empty() and car["drawn"]
		_draw_fitted(_fitted[i], [car["node"]] if drawn else [], camera)
	_draw_fitted(_fitted[_stage.CARS], frame["moving"], camera)


func free_maps() -> void:
	for map in _fitted:
		map.free_map()
	_fitted.clear()








## A map fitted to `nodes`' boxes, one texel per pixel their shadow covers;
## hidden without any.
func _draw_fitted(map: RefCounted, nodes: Array, camera: Camera3D) -> void:
	var corners := PackedVector3Array()
	for node: Node3D in nodes:
		_box_corners(node, corners)
	if corners.is_empty():
		map.hide()
		return
	var axes := _axes(Vector3.RIGHT)
	var low := Vector2(INF, INF)
	var high := -low
	var base := INF
	for p in corners:
		low = low.min(Vector2(p.dot(axes.x), p.dot(axes.y)))
		high = high.max(Vector2(p.dot(axes.x), p.dot(axes.y)))
		base = minf(base, p.y)
	var width := maxf(high.x - low.x, high.y - low.y)
	if width <= 0.0:
		map.hide()
		return
	var shadow := corners.duplicate()
	for p in corners:
		shadow.append(p - _to_sun * (p.y - base) / _to_sun.y)
	var side := clampi(ceili(_screen_size(camera, shadow)), FITTED_MIN_SIDE, FITTED_MAX_SIDE)
	if map.side > 0 and side * REFIT > map.side and side < map.side * REFIT:
		side = map.side
	# nothing moved and the texels still fit: the last drawing stands
	var contents := _contents(nodes)
	if side == map.side and contents == map.contents and map.current:
		return
	map.contents = contents
	var depth := _sun_span(corners)
	map.draw(axes, (low + high) * 0.5, width, side, depth.y + DEPTH_MARGIN, depth.x - DEPTH_MARGIN)


## Axes for a map: z towards the sun, x along `right` across the rays.
func _axes(right: Vector3) -> Basis:
	var x := right - _to_sun * right.dot(_to_sun)
	if x.length() < 1e-4:
		x = Vector3.RIGHT - _to_sun * _to_sun.x
	x = x.normalized()
	return Basis(x, _to_sun.cross(x), _to_sun)






## The widest extent on screen, in pixels, of the points before the camera.
func _screen_size(camera: Camera3D, points: PackedVector3Array) -> float:
	var size := camera.get_viewport().get_visible_rect().size
	var stretch := ShapeMesh.horizontal_stretch(camera)
	var low := Vector2(INF, INF)
	var high := -low
	for p in points:
		if camera.is_position_behind(p):
			continue
		var s := camera.unproject_position(p)
		s.x = size.x * 0.5 + (s.x - size.x * 0.5) * stretch
		low = low.min(s)
		high = high.max(s)
	if low.x > high.x:
		return 0.0
	high = high.min(size)
	low = low.max(Vector2.ZERO)
	return maxf(high.x - low.x, high.y - low.y)




## `points`' span along the sun: (lowest, highest).
func _sun_span(points: PackedVector3Array) -> Vector2:
	var depth := Vector2(INF, -INF)
	for p in points:
		depth = Vector2(minf(depth.x, p.dot(_to_sun)), maxf(depth.y, p.dot(_to_sun)))
	return depth


## The corners of the box from the ground to the top of the track's drawings,
## across the whole grid.
func _track_box(drawings: Array) -> PackedVector3Array:
	var top := 0.0
	var corners := PackedVector3Array()
	for drawing: Dictionary in drawings:
		_box_corners(drawing["node"], corners)
	for p in corners:
		top = maxf(top, p.y)
	var width := Track.SIZE * TrackView.TILE
	var out := PackedVector3Array()
	for x in [0.0, width]:
		for y in [0.0, top]:
			for z in [0.0, -width]:
				out.append(Vector3(x, y, z))
	return out


## What `nodes`' drawings look like now: each one's pose, mesh and box.
func _contents(nodes: Array) -> Array:
	var out := []
	for node: Node3D in nodes:
		_add_contents(node, out)
	return out


func _add_contents(node: Node3D, out: Array) -> void:
	if node is MeshInstance3D and node.visible:
		var mesh: Mesh = (node as MeshInstance3D).mesh
		out.append([node.global_transform, mesh, mesh.get_aabb() if mesh != null else AABB()])
	for child in node.get_children():
		if child is Node3D:
			_add_contents(child, out)


## The world corners of `node`'s and its children's drawings' boxes.
func _box_corners(node: Node3D, out: PackedVector3Array) -> void:
	if node is VisualInstance3D and node.visible:
		var box := (node as VisualInstance3D).get_aabb()
		if box.size != Vector3.ZERO:
			for i in 8:
				out.append(node.global_transform * box.get_endpoint(i))
	for child in node.get_children():
		if child is Node3D:
			_box_corners(child, out)
