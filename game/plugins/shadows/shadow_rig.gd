extends RefCounted
## One race view's shadow maps: cascades over the camera's view for the track,
## redrawn when the view leaves them; each picture, maps of what moves.

## Design choices: the first cascade's texels match a pixel this far away,
## each cascade reaches this many times further, and at most this many.
const NEAREST := 1.0
const SPLIT := 2.0
const MAX_CASCADES := 8
## Design choice: the largest texture side, and the border a cascade keeps
## around the view so small moves need no redraw, as a share of its width.
const MAX_SIDE := 4096
const MARGIN := 0.15
## Design choice: a map is drawn again when its texels should be this many
## times finer or coarser.
const REFIT := 1.3
## Design choice for frame time: cascades drawn again per picture, finest
## first. One not yet drawn again still holds the track where it reaches.
const CASCADE_DRAWS := 1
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
var _cascades: Array = []
## The cars' maps, then the crash pieces' and start truck's.
var _fitted: Array = []
var _to_sun: Vector3
var _shadow_map: GDScript
## The corners of the box around the track's drawings.
var _box := PackedVector3Array()
## The frame's track_changes when the cascades were checked.
var _track_changes := 0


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
	_box = _track_box(frame["tile_drawings"])
	var depth := _sun_span(_box)
	RenderingServer.global_shader_parameter_set(_stage.depth_name(_seat), Vector2(depth.x, depth.y - depth.x))


func update(frame: Dictionary) -> void:
	var camera: Camera3D = frame["camera"]
	if frame["track_changes"] != _track_changes:
		_track_changes = frame["track_changes"]
		# a sign fell or stood up again: every cascade draws the track anew
		for map in _cascades:
			map.current = false
	_update_cascades(camera)
	var cars: Array = frame["cars"]
	for i in _stage.CARS:
		var car: Dictionary = cars[i] if i < cars.size() else {}
		var drawn: bool = not car.is_empty() and car["drawn"]
		_draw_fitted(_fitted[i], [car["node"]] if drawn else [], camera)
	_draw_fitted(_fitted[_stage.CARS], frame["moving"], camera)


func free_maps() -> void:
	for map in _cascades + _fitted:
		map.free_map()
	_cascades.clear()
	_fitted.clear()


func _update_cascades(camera: Camera3D) -> void:
	var far := _track_reach(camera)
	var near := camera.near
	var count := 0
	var draws := CASCADE_DRAWS
	while count < MAX_CASCADES and near < far:
		var reach := far if count == MAX_CASCADES - 1 else minf(far, NEAREST * pow(SPLIT, count + 1))
		if count == _cascades.size():
			_cascades.append(_shadow_map.new(_stage.cascade_name(_seat, count), _parent, _world, ViewRegistry.LAYER_TRACK))
		var corners := _view_corners(camera, near, reach)
		var wanted := _pixel_size(camera, maxf(near, NEAREST))
		if draws > 0 and not _cascade_fits(_cascades[count], corners, wanted):
			_draw_cascade(_cascades[count], camera, corners, wanted)
			draws -= 1
		near = reach
		count += 1
	while _cascades.size() > count:
		_cascades.pop_back().free_map()


## Whether `map` still holds the view's `corners` with texels near `wanted`.
func _cascade_fits(map: RefCounted, corners: PackedVector3Array, wanted: float) -> bool:
	if map.side == 0:
		return false
	var local := PackedVector3Array()
	for p in corners:
		local.append(map.local(p))
	var finest: float = map.extent / MAX_SIDE
	var texel := maxf(wanted, finest)
	return map.holds(local) and texel * REFIT > map.texel and texel < map.texel * REFIT


## `map` around the view's `corners`, its texels the size `wanted`.
func _draw_cascade(map: RefCounted, camera: Camera3D, corners: PackedVector3Array, wanted: float) -> void:
	var axes := _axes(camera.global_basis.x)
	var low := Vector2(INF, INF)
	var high := -low
	for p in corners:
		var at := Vector2(p.dot(axes.x), p.dot(axes.y))
		low = low.min(at)
		high = high.max(at)
	var width := maxf(high.x - low.x, high.y - low.y) * (1.0 + 2.0 * MARGIN)
	var side := clampi(ceili(width / wanted), 1, MAX_SIDE)
	var texel := width / side
	var centre := ((low + high) * 0.5 / texel).round() * texel
	var depth := _sun_span(_box)
	map.draw(axes, centre, width, side, depth.y + DEPTH_MARGIN, depth.x - DEPTH_MARGIN)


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


## The world corners of what the picture shows from `near` to `far` ahead.
func _view_corners(camera: Camera3D, near: float, far: float) -> PackedVector3Array:
	var size := camera.get_viewport().get_visible_rect().size
	var stretch := ShapeMesh.horizontal_stretch(camera)
	var out := PackedVector3Array()
	for d in [near, far]:
		for corner in [Vector2.ZERO, Vector2(size.x, 0.0), Vector2(0.0, size.y), size]:
			# the drawings stretch x by H_STRETCH: the camera sees less wide
			var x: float = size.x * 0.5 + (corner.x - size.x * 0.5) / stretch
			out.append(camera.project_position(Vector2(x, corner.y), d))
	return out


## The world size of one picture pixel `distance` ahead of the camera.
func _pixel_size(camera: Camera3D, distance: float) -> float:
	var size := camera.get_viewport().get_visible_rect().size
	var centre := size * 0.5
	var at := camera.project_position(centre, distance)
	var down := camera.project_position(centre + Vector2(0.0, 1.0), distance)
	var across := camera.project_position(centre + Vector2(1.0, 0.0), distance)
	return minf(at.distance_to(down), at.distance_to(across) / ShapeMesh.horizontal_stretch(camera))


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


## How far ahead of the camera the track's farthest corner lies.
func _track_reach(camera: Camera3D) -> float:
	var forward := -camera.global_basis.z
	var reach := 0.0
	for p in _box:
		reach = maxf(reach, (p - camera.global_position).dot(forward))
	return minf(reach, camera.far)


## `points`' span along the sun: (lowest, highest).
func _sun_span(points: PackedVector3Array) -> Vector2:
	var depth := Vector2(INF, -INF)
	for p in points:
		depth = Vector2(minf(depth.x, p.dot(_to_sun)), maxf(depth.y, p.dot(_to_sun)))
	return depth


## The corners of the box from the ground to the top of the track's drawings
## (or of its plateau), across the whole grid.
func _track_box(tile_drawings: Callable) -> PackedVector3Array:
	var top := TrackMap.PLATEAU_HEIGHT * ShapeMesh.SCALE
	var corners := PackedVector3Array()
	for row in Track.SIZE:
		for col in Track.SIZE:
			for drawing: Dictionary in tile_drawings.call(col, row):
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
