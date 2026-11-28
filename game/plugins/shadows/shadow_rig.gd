extends RefCounted
## One race view's maps of what moves: each car's, and the crash pieces' and
## start truck's, fitted to them each picture.

var _stage: GDScript
var _shadow_map: GDScript
var _views: StuntsPlugin.ViewsApi
var _seat := 0
## The cars' maps, then the map of the other moving drawings.
var _fitted: Array = []
## Face-off timing only: SHADOWS_NO_CAR_MAPS=1 leaves the cars' maps hidden.
var _no_car_maps := OS.get_environment("SHADOWS_NO_CAR_MAPS") == "1"
## The depths along the sun that the stage's codes span: the track's box,
## grown to hold every caster seen since, such as a car high in a jump.
var _depth := Vector2.ZERO
## False when the view refused one of the maps.
var placed := false


func _init(stage: GDScript, shadow_map: GDScript, views: StuntsPlugin.ViewsApi, frame: Dictionary) -> void:
	_stage = stage
	_shadow_map = shadow_map
	_views = views
	_seat = frame["seat"]
	for i in _stage.CARS:
		_fitted.append(shadow_map.new(_stage.car_name(_seat, i), views, frame, ViewRegistry.LAYER_CAR + i))
	_fitted.append(shadow_map.new(_stage.moving_name(_seat), views, frame, ViewRegistry.LAYER_MOVING))
	placed = _fitted.all(func(map: RefCounted) -> bool: return map.placed)
	if not placed:
		return
	_set_depth(shadow_map.sun_span(_track_box(shadow_map, frame["track_drawings"]), _stage.to_sun()))


func update(frame: Dictionary) -> void:
	var camera: Camera3D = frame["camera"]
	var axes: Basis = _stage.sun_axes()
	var cars: Array = frame["cars"]
	var holds: Array = []
	for i in _stage.CARS:
		var car: Dictionary = cars[i] if i < cars.size() else {}
		var drawn: bool = not car.is_empty() and car["drawn"]
		holds.append([car["node"]] if drawn else [])
	holds.append(frame["moving"])
	var per_map: Array[PackedVector3Array] = []
	for nodes: Array in holds:
		var corners := PackedVector3Array()
		for node: Node3D in nodes:
			_shadow_map.box_corners(node, corners)
		per_map.append(corners)
	_hold_casters(per_map)
	for i in _fitted.size():
		if _no_car_maps and i < _stage.CARS:
			continue
		_fitted[i].fit(holds[i], per_map[i], camera, axes)


## Grows the depth span to hold every map's corners (an array per map); the
## maps are drawn again, as their codes meant other depths.
func _hold_casters(per_map: Array[PackedVector3Array]) -> void:
	var corners := PackedVector3Array()
	for map_corners in per_map:
		corners.append_array(map_corners)
	if corners.is_empty():
		return
	var span: Vector2 = _shadow_map.sun_span(corners, _stage.to_sun())
	if span.x >= _depth.x and span.y <= _depth.y:
		return
	_set_depth(Vector2(minf(span.x, _depth.x), maxf(span.y, _depth.y)))
	for map in _fitted:
		map.current = false


func _set_depth(depth: Vector2) -> void:
	_depth = depth
	_views.set_shader_global(_stage.depth_name(_seat), Vector2(depth.x, depth.y - depth.x))


func free_maps() -> void:
	for map in _fitted:
		map.free_map()
	_fitted.clear()


## The corners of the box from the ground to the top of the track's drawings,
## across the whole grid.
static func _track_box(shadow_map: GDScript, drawings: Array) -> PackedVector3Array:
	var top := 0.0
	var corners := PackedVector3Array()
	for drawing: Dictionary in drawings:
		shadow_map.box_corners(drawing["node"], corners)
	for p in corners:
		top = maxf(top, p.y)
	var width := Track.SIZE * TrackView.TILE
	var out := PackedVector3Array()
	for x in [0.0, width]:
		for y in [0.0, top]:
			for z in [0.0, -width]:
				out.append(Vector3(x, y, z))
	return out
