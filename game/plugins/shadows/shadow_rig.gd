extends RefCounted
## One race view's shadow maps: cascades over the camera's view for the track,
## redrawn when the view leaves them, and one map per drawn car every picture.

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
## Design choice: a car map's side in texels, at least and at most.
const CAR_MIN_SIDE := 32
const CAR_MAX_SIDE := 2048
## The track's tiles across, and the height its box reaches (world units).
const TRACK_TILES := 30
const TRACK_TOP := 60.0

var _stage: GDScript
var _parent: Node
var _world: World3D
var _cascades: Array = []
var _cars: Array = []
var _to_sun: Vector3
var _shadow_map: GDScript


func _init(stage: GDScript, shadow_map: GDScript, frame: Dictionary) -> void:
	_stage = stage
	_shadow_map = shadow_map
	_to_sun = stage.to_sun()
	_parent = frame["root"]
	var camera: Camera3D = frame["camera"]
	_world = camera.get_world_3d()
	for i in _stage.CARS:
		_cars.append(_shadow_map.new(_stage.CAR % i, _parent, _world, ViewRegistry.LAYER_CAR + i))


func update(frame: Dictionary) -> void:
	var camera: Camera3D = frame["camera"]
	_update_cascades(camera)
	var cars: Array = frame["cars"]
	for i in _cars.size():
		var car: Dictionary = cars[i] if i < cars.size() else {}
		if car.is_empty() or not car["drawn"] or not (car["node"] as Node3D).visible:
			_cars[i].hide()
		else:
			_draw_car(_cars[i], car["node"], camera)


func free_maps() -> void:
	for map in _cascades + _cars:
		map.free_map()
	_cascades.clear()
	_cars.clear()


func _update_cascades(camera: Camera3D) -> void:
	var far := _track_reach(camera)
	var near := camera.near
	var count := 0
	while count < MAX_CASCADES and near < far:
		var reach := far if count == MAX_CASCADES - 1 else minf(far, NEAREST * pow(SPLIT, count + 1))
		if count == _cascades.size():
			_cascades.append(_shadow_map.new(_stage.CASCADE % count, _parent, _world, ViewRegistry.LAYER_TRACK))
		_fit_cascade(_cascades[count], camera, near, reach)
		near = reach
		count += 1
	while _cascades.size() > count:
		_cascades.pop_back().free_map()


## Draws `map` again when the view from `near` to `far` has left it or its
## texels no longer match the screen's pixels there.
func _fit_cascade(map: RefCounted, camera: Camera3D, near: float, far: float) -> void:
	var corners := _view_corners(camera, near, far)
	var wanted := _pixel_size(camera, maxf(near, NEAREST))
	if map.side > 0:
		var local := PackedVector3Array()
		for p in corners:
			local.append(map.local(p))
		var finest: float = map.extent / MAX_SIDE
		var texel := maxf(wanted, finest)
		if map.holds(local) and texel * REFIT > map.texel and texel < map.texel * REFIT:
			return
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
	var depth := _track_depth()
	map.draw(axes, centre, width, side, depth.y, depth.x)


## A car's map fitted to its box, one texel per pixel its shadow covers.
func _draw_car(map: RefCounted, node: Node3D, camera: Camera3D) -> void:
	var corners := PackedVector3Array()
	_box_corners(node, corners)
	var axes := _axes(Vector3.RIGHT)
	var low := Vector2(INF, INF)
	var high := -low
	var depth := Vector2(INF, -INF)
	var base := INF
	for p in corners:
		low = low.min(Vector2(p.dot(axes.x), p.dot(axes.y)))
		high = high.max(Vector2(p.dot(axes.x), p.dot(axes.y)))
		depth = Vector2(minf(depth.x, p.dot(_to_sun)), maxf(depth.y, p.dot(_to_sun)))
		base = minf(base, p.y)
	var width := maxf(high.x - low.x, high.y - low.y)
	if width <= 0.0:
		map.hide()
		return
	var shadow := corners.duplicate()
	for p in corners:
		shadow.append(p - _to_sun * (p.y - base) / _to_sun.y)
	var pixels := _screen_size(camera, shadow)
	var side := clampi(ceili(pixels), CAR_MIN_SIDE, CAR_MAX_SIDE)
	if map.side > 0 and side * REFIT > map.side and side < map.side * REFIT:
		side = map.side
	map.draw(axes, (low + high) * 0.5, width, side, depth.y + 1.0, depth.x - 1.0)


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


## The largest extent on screen, in pixels, of the points in front of the camera.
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
	for p in _track_box():
		reach = maxf(reach, (p - camera.global_position).dot(forward))
	return minf(reach, camera.far)


## The track box's span along the sun: (lowest, highest) plus a margin.
func _track_depth() -> Vector2:
	var depth := Vector2(INF, -INF)
	for p in _track_box():
		depth = Vector2(minf(depth.x, p.dot(_to_sun)), maxf(depth.y, p.dot(_to_sun)))
	return depth + Vector2(-1.0, 1.0)


func _track_box() -> PackedVector3Array:
	var width := TRACK_TILES * TrackView.TILE
	var out := PackedVector3Array()
	for x in [0.0, width]:
		for y in [0.0, TRACK_TOP]:
			for z in [0.0, -width]:
				out.append(Vector3(x, y, z))
	return out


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
