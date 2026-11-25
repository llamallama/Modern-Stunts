extends RefCounted
## One race view's maps of what moves: each car's, and the crash pieces' and
## start truck's, fitted to them each picture.

var _stage: GDScript
## The cars' maps, then the map of the other moving drawings.
var _fitted: Array = []


func _init(stage: GDScript, shadow_map: GDScript, frame: Dictionary) -> void:
	_stage = stage
	var seat: int = frame["seat"]
	var parent: Node = frame["root"]
	var world := (frame["camera"] as Camera3D).get_world_3d()
	for i in _stage.CARS:
		_fitted.append(shadow_map.new(_stage.car_name(seat, i), parent, world, ViewRegistry.LAYER_CAR + i))
	_fitted.append(shadow_map.new(_stage.moving_name(seat), parent, world, ViewRegistry.LAYER_MOVING))
	var depth: Vector2 = shadow_map.sun_span(_track_box(shadow_map, frame["track_drawings"]), _stage.to_sun())
	RenderingServer.global_shader_parameter_set(_stage.depth_name(seat), Vector2(depth.x, depth.y - depth.x))


func update(frame: Dictionary) -> void:
	var camera: Camera3D = frame["camera"]
	var axes: Basis = _stage.sun_axes()
	var cars: Array = frame["cars"]
	for i in _stage.CARS:
		var car: Dictionary = cars[i] if i < cars.size() else {}
		var drawn: bool = not car.is_empty() and car["drawn"]
		_fitted[i].fit([car["node"]] if drawn else [], camera, axes)
	_fitted[_stage.CARS].fit(frame["moving"], camera, axes)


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
