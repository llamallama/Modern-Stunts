extends RefCounted
## Each picture, the track triangles over each car's box across the rays, in
## numbers from its centre, small enough for weak GPUs' half floats.

## Design choice: the box reaches this far (world units) past the car.
const MARGIN := 0.1
## A car's box reaches at most this far from its centre, about twice the
## original cars' 0.52, so a huge car shape can't take in the whole track.
const MAX_HALF := 1.0

var _stage: GDScript
var _shadow_map: GDScript
var _views: StuntsPlugin.ViewsApi
var _bake: RefCounted
var _textures: Array[ImageTexture] = []
## Per triangle, the last car box that took it.
var _seen := PackedInt32Array()
var _visit := 0


func _init(stage: GDScript, shadow_map: GDScript, views: StuntsPlugin.ViewsApi, bake: RefCounted) -> void:
	_stage = stage
	_shadow_map = shadow_map
	_views = views
	_bake = bake
	_seen.resize(bake.slots.size())
	_seen.fill(-1)
	for car in _stage.CARS:
		_textures.append(ImageTexture.new())


## For the frame's cars; `standing` is the frame's signs_standing, `pose`
## its animated_paint.
func update(cars: Array, standing: Array, pose: int) -> void:
	var to_sun := Transform3D(_stage.sun_axes().transposed(), Vector3.ZERO)
	for car in _stage.CARS:
		var info: Dictionary = cars[car] if car < cars.size() else {}
		var corners := PackedVector3Array()
		if not info.is_empty() and info["drawn"]:
			_shadow_map.box_corners(info["node"], corners)
		var name: String = _stage.near_name(car)
		if corners.is_empty():
			_views.set_shader_global(name + "_box", Vector4.ZERO)
			continue
		corners = to_sun * corners
		var low := corners[0]
		var high := corners[0]
		for p in corners:
			low = low.min(p)
			high = high.max(p)
		var centre := (low + high) * 0.5
		var half := minf(maxf(high.x - low.x, high.y - low.y) * 0.5 + MARGIN, MAX_HALF)
		var data := _triangles(Rect2(centre.x - half, centre.y - half, 2.0 * half, 2.0 * half), centre, low.z - MARGIN, standing, pose)
		var count := data.size() / 12
		_upload(car, data)
		_views.set_shader_global(name + "_box", Vector4(centre.x, centre.y, half, count))
		_views.set_shader_global(name + "_depth", Vector2(centre.z, (high.z - low.z) * 0.5 + MARGIN))


## The standing casters over `box` that reach nearer the sun than `lowest`,
## cut to the box, as stage.gd's three texels a triangle.
func _triangles(box: Rect2, centre: Vector3, lowest: float, standing: Array, pose: int) -> PackedFloat32Array:
	var out := PackedFloat32Array()
	var square := PackedVector2Array([box.position, Vector2(box.end.x, box.position.y), box.end, Vector2(box.position.x, box.end.y)])
	var bake := _bake
	_visit += 1
	var first: Vector2i = bake.cell_at(box.position)
	var last: Vector2i = bake.cell_at(box.end)
	for y in range(first.y, last.y + 1):
		for x in range(first.x, last.x + 1):
			for t: int in bake.cells[y * bake.grid_size.x + x]:
				if _seen[t] == _visit:
					continue
				_seen[t] = _visit
				var slot: int = bake.slots[t]
				var caster_pose: int = bake.poses[t]
				if (slot > 0 and not standing[slot - 1]) or (caster_pose >= 0 and caster_pose != pose):
					continue
				var a: Vector3 = bake.corners[t * 3]
				var b: Vector3 = bake.corners[t * 3 + 1]
				var c: Vector3 = bake.corners[t * 3 + 2]
				if maxf(a.z, maxf(b.z, c.z)) <= lowest:
					continue
				var triangle := PackedVector2Array([Vector2(a.x, a.y), Vector2(b.x, b.y), Vector2(c.x, c.y)])
				for piece in Geometry2D.intersect_polygons(triangle, square):
					for k in range(1, piece.size() - 1):
						for p in [piece[0], piece[k], piece[k + 1]]:
							out.append_array([p.x - centre.x, p.y - centre.y, _depth_at(a, b, c, p) - centre.z])
	return _as_texels(out)


## The depth of triangle (a, b, c)'s plane at `p` across the rays.
static func _depth_at(a: Vector3, b: Vector3, c: Vector3, p: Vector2) -> float:
	var n := (b - a).cross(c - a)
	return a.z - (n.x * (p.x - a.x) + n.y * (p.y - a.y)) / n.z


## Nine numbers a triangle (each corner's x, y, depth) as stage.gd reads
## them: (ax, ay, bx, by), (cx, cy, a depth, b depth), (c depth, 0, 0, 0).
static func _as_texels(corners: PackedFloat32Array) -> PackedFloat32Array:
	var out := PackedFloat32Array()
	for t in corners.size() / 9:
		var v := corners.slice(t * 9, t * 9 + 9)
		out.append_array([v[0], v[1], v[3], v[4], v[6], v[7], v[2], v[5], v[8], 0.0, 0.0, 0.0])
	return out


func _upload(car: int, data: PackedFloat32Array) -> void:
	var texels := maxi(data.size() / 4, 1)
	data.resize(texels * 4)
	var image := Image.create_from_data(texels, 1, false, Image.FORMAT_RGBAF, data.to_byte_array())
	# weak GPUs keep only half floats and warn on each upload of full ones
	image.convert(Image.FORMAT_RGBAH)
	var texture := _textures[car]
	if texture.get_width() == texels:
		texture.update(image)
	else:
		texture.set_image(image)
		_views.set_shader_global(_stage.near_name(car), texture)
