extends RefCounted
## One shadow map: an orthographic camera looking down the sun's rays draws one
## render layer of a view's world as depth colours into a square texture.

## The global uniforms' base name (stage.gd's map_names).
var name: String
var viewport: SubViewport
var camera: Camera3D
## The last drawing's axes (z towards the sun), centre in those axes' x and
## y, width, texture side and texel size; side 0 before the first.
var axes := Basis()
var centre := Vector2.ZERO
var extent := 0.0
var side := 0
var texel := 0.0
## False once what the map draws has changed since it was drawn.
var current := false
## A fitted map's drawings as they were drawn (shadow_rig.gd's _contents).
var contents := []


func _init(map_name: String, parent: Node, world: World3D, layer: int) -> void:
	name = map_name
	viewport = SubViewport.new()
	viewport.world_3d = world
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
	parent.add_child(viewport)
	camera.current = true
	RenderingServer.global_shader_parameter_set(name, viewport.get_texture())
	hide()


## Draws the map once, `map_side` texels across `width`, centred on `at` in
## `basis`' x and y, seeing from `top` to `bottom` along its z.
func draw(basis: Basis, at: Vector2, width: float, map_side: int, top: float, bottom: float) -> void:
	axes = basis
	centre = at
	extent = width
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
	RenderingServer.global_shader_parameter_set(name + "_from", Projection(from))
	RenderingServer.global_shader_parameter_set(name + "_texel", Vector2(texel, 1.0))


## The shaders stop reading the map.
func hide() -> void:
	RenderingServer.global_shader_parameter_set(name + "_texel", Vector2.ZERO)
	current = false


## `point` in the drawn map's axes: x and y across it, z towards the sun.
func local(point: Vector3) -> Vector3:
	return Vector3(point.dot(axes.x), point.dot(axes.y), point.dot(axes.z))


## Whether the map is current and `points` (in its axes) all lie inside it.
func holds(points: PackedVector3Array) -> bool:
	if not current:
		return false
	var half := extent * 0.5
	for p in points:
		if absf(p.x - centre.x) > half or absf(p.y - centre.y) > half:
			return false
	return true


## Its viewport may have gone already, with its race view.
func free_map() -> void:
	hide()
	if is_instance_valid(viewport):
		viewport.queue_free()
