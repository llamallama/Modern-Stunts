extends RefCounted
## One shadow map: an orthographic camera looking down the sun's rays draws one
## render layer of a view's world as depth colours into a square texture,
## fitted to what it holds each picture.

## Design choice: a map is drawn again when its texels should be this many
## times finer or coarser.
const REFIT := 1.3
## Design choice: a map's side in texels, at least and at most.
const MIN_SIDE := 32
const MAX_SIDE := 2048
## A map's camera starts and ends this far (world units) past what it draws,
## so nothing lies on its near or far plane.
const DEPTH_MARGIN := 1.0

## The global uniforms' base name (stage.gd's map_names).
var name: String
var _views: StuntsPlugin.ViewsApi
var viewport: SubViewport
var camera: Camera3D
## The last drawing's texture side and texel size; side 0 before the first.
var side := 0
var texel := 0.0
## False once what the map draws has changed since it was drawn.
var current := false
## False when the view refused the map's viewport; the map then draws nothing.
var placed := false
## The drawings as they were drawn (_contents).
var contents := []
## The circle's radius the map spans, kept while the drawings turn inside it,
## so its texels stay put.
var radius := 0.0


## Drawn in the world of `frame`'s view, from `layer` and the depth layer.
func _init(map_name: String, views: StuntsPlugin.ViewsApi, frame: Dictionary, layer: int) -> void:
	name = map_name
	_views = views
	viewport = SubViewport.new()
	viewport.world_3d = (frame["camera"] as Camera3D).get_world_3d()
	viewport.positional_shadow_atlas_size = 0
	viewport.render_target_update_mode = SubViewport.UPDATE_DISABLED
	camera = Camera3D.new()
	camera.projection = Camera3D.PROJECTION_ORTHOGONAL
	camera.cull_mask = ViewRegistry.layer_bit(layer) | ViewRegistry.layer_bit(ViewRegistry.LAYER_DEPTH)
	# black is below every depth code: nothing drawn there
	var env := Environment.new()
	env.background_mode = Environment.BG_COLOR
	env.background_color = Color.BLACK
	camera.environment = env
	viewport.add_child(camera)
	placed = views.add_node(frame, viewport)
	if not placed:
		viewport.free()
		return
	camera.current = true
	views.set_shader_global(name, viewport.get_texture())
	hide()


## Fitted round `nodes` (their box_corners in `corners`), a texel per shadow
## pixel in `seen_by`, on a grid that holds still; hidden without any.
func fit(nodes: Array, corners: PackedVector3Array, seen_by: Camera3D, axes: Basis) -> void:
	var centre := Vector3.ZERO
	for node: Node3D in nodes:
		centre += node.global_position / nodes.size()
	if corners.is_empty():
		hide()
		return
	var reach := 0.0
	var base := INF
	for p in corners:
		reach = maxf(reach, p.distance_to(centre))
		base = minf(base, p.y)
	if reach > radius or reach * REFIT < radius:
		radius = reach
	var shadow := corners.duplicate()
	var reach_ground := corners.duplicate()
	for p in corners:
		shadow.append(p - axes.z * (p.y - base) / axes.z.y)
		reach_ground.append(p - axes.z * p.y / axes.z.y)
	if not _may_show(seen_by, reach_ground):
		hide()
		return
	var inner := clampi(ceili(_screen_size(seen_by, shadow)), MIN_SIDE, MAX_SIDE)
	if side > 0 and inner * REFIT > side - 2 and inner < (side - 2) * REFIT:
		inner = side - 2
	# nothing moved and the texels still fit: the last drawing stands
	var now := _contents(nodes)
	if inner + 2 == side and now == contents and current:
		return
	contents = now
	# the circle on whole texels, one texel spare each side for the snap
	var step := 2.0 * radius / inner
	var at := (Vector2(centre.dot(axes.x), centre.dot(axes.y)) / step).round() * step
	var depth := sun_span(corners, axes.z)
	draw(axes, at, step * (inner + 2), inner + 2, depth.y + DEPTH_MARGIN, depth.x - DEPTH_MARGIN)


## Draws the map once, `map_side` texels across `width`, centred on `at` in
## `basis`' x and y, seeing from `top` to `bottom` along its z.
func draw(basis: Basis, at: Vector2, width: float, map_side: int, top: float, bottom: float) -> void:
	texel = width / map_side
	if map_side != side:
		side = map_side
		viewport.size = Vector2i(side, side)
	camera.size = width
	camera.near = 0.0
	camera.far = top - bottom
	camera.global_transform = Transform3D(basis, basis.x * at.x + basis.y * at.y + basis.z * top)
	viewport.render_target_update_mode = SubViewport.UPDATE_ONCE
	current = true
	var rows := Basis(basis.x / width, -basis.y / width, basis.z).transposed()
	var from := Transform3D(rows, Vector3(0.5 - at.x / width, 0.5 + at.y / width, 0.0))
	_views.set_shader_global(name + "_from", Projection(from))
	_views.set_shader_global(name + "_texel", Vector2(texel, 1.0))


## The shaders stop reading the map.
func hide() -> void:
	_views.set_shader_global(name + "_texel", Vector2.ZERO)
	current = false


## Its viewport may have gone already, with its view.
func free_map() -> void:
	hide()
	if is_instance_valid(viewport):
		viewport.queue_free()


## `points`' span along `to_sun`: (lowest, highest).
static func sun_span(points: PackedVector3Array, to_sun: Vector3) -> Vector2:
	var depth := Vector2(INF, -INF)
	for p in points:
		depth = Vector2(minf(depth.x, p.dot(to_sun)), maxf(depth.y, p.dot(to_sun)))
	return depth


## The world corners of `node`'s and its children's drawings' boxes.
static func box_corners(node: Node3D, out: PackedVector3Array) -> void:
	if node is VisualInstance3D and node.visible:
		var box := (node as VisualInstance3D).get_aabb()
		if box.size != Vector3.ZERO:
			for i in 8:
				out.append(node.global_transform * box.get_endpoint(i))
	for child in node.get_children():
		if child is Node3D:
			box_corners(child, out)


## The world corners of a track drawing's box (the frame's track_drawings):
## the box around its shape's points.
static func drawing_corners(drawing: Dictionary, out: PackedVector3Array) -> void:
	var shape: StuntsShape = drawing["shape"]
	if shape == null or shape.verts.is_empty():
		return
	var box := AABB(_in_godot(shape.verts[0]), Vector3.ZERO)
	for v in shape.verts:
		box = box.expand(_in_godot(v))
	var at: Transform3D = drawing["transform"]
	for i in 8:
		out.append(at * box.get_endpoint(i))


static func _in_godot(v: Vector3) -> Vector3:
	return Vector3(v.x, v.y, -v.z) * ShapeMesh.SCALE


## The widest extent on screen, in pixels, of the points before the camera.
static func _screen_size(seen_by: Camera3D, points: PackedVector3Array) -> float:
	var box := _screen_box(seen_by, points)
	var low: Vector2 = box["low"]
	var high: Vector2 = box["high"]
	if low.x > high.x:
		return 0.0
	high = high.min(box["size"])
	low = low.max(Vector2.ZERO)
	return maxf(high.x - low.x, high.y - low.y)


## False when every point lies off one side of `seen_by`'s picture; a map
## that holds the casters and their shadows down to the ground then shows none.
static func _may_show(seen_by: Camera3D, points: PackedVector3Array) -> bool:
	var box := _screen_box(seen_by, points)
	if box["behind"]:
		return true
	var low: Vector2 = box["low"]
	var high: Vector2 = box["high"]
	var size: Vector2 = box["size"]
	return high.x >= 0.0 and high.y >= 0.0 and low.x <= size.x and low.y <= size.y


## The screen box (low, high) of the points before `seen_by`, stretched as
## drawn, whether any point lies behind it, and the screen's size.
static func _screen_box(seen_by: Camera3D, points: PackedVector3Array) -> Dictionary:
	var size := seen_by.get_viewport().get_visible_rect().size
	var stretch := ShapeMesh.horizontal_stretch(seen_by)
	var low := Vector2(INF, INF)
	var high := -low
	var behind := false
	for p in points:
		if seen_by.is_position_behind(p):
			behind = true
			continue
		var s := seen_by.unproject_position(p)
		s.x = size.x * 0.5 + (s.x - size.x * 0.5) * stretch
		low = low.min(s)
		high = high.max(s)
	return {"low": low, "high": high, "behind": behind, "size": size}


## What `nodes`' drawings look like now: each one's pose, mesh and box.
static func _contents(nodes: Array) -> Array:
	var out := []
	for node: Node3D in nodes:
		_add_contents(node, out)
	return out


static func _add_contents(node: Node3D, out: Array) -> void:
	if node is MeshInstance3D and node.visible:
		var mesh: Mesh = (node as MeshInstance3D).mesh
		out.append([node.global_transform, mesh, mesh.get_aabb() if mesh != null else AABB()])
	for child in node.get_children():
		if child is Node3D:
			_add_contents(child, out)
