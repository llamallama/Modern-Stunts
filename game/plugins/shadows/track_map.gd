extends RefCounted
## The standing track triangles seen from the sun, drawn once into a texture:
## each texel holds the nearest triangle at its centre, or EDGE where any
## triangle's edge crosses it (stage.gd's track_shadow reads it).

## Design choice: the map's longer side in texels.
const MAX_SIDE := 4096
## An edge's band reaches a texel's half-diagonal plus this many texels past
## it, so the rasterizer's rounding cannot miss a texel the edge crosses.
const EDGE_MARGIN := 0.25
## The camera starts and ends this far (world units) past the triangles.
const DEPTH_MARGIN := 1.0

const _OPAQUE := """
shader_type spatial;
render_mode unshaded, cull_disabled;
void fragment() {
	ALBEDO = COLOR.rgb;
}
"""
## The alpha pass comes after the opaque one, so the bands cover the IDs.
const _BANDS := """
shader_type spatial;
render_mode unshaded, cull_disabled, depth_test_disabled, depth_draw_never;
void fragment() {
	ALBEDO = COLOR.rgb;
	ALPHA = 1.0;
}
"""

var texture: ViewportTexture
## (left x, top y, 1 / texel, 0) across the sun's rays, and (columns, rows).
var place := Vector4.ZERO
var size := Vector2.ZERO
var _viewport: SubViewport
## False when the view refused the map's viewport; the map then draws nothing.
var placed := false
## [slot, tag, MeshInstance3D] per group of triangles (track_casters.gd).
var _groups: Array = []
## Whether a group shows only in one pose of the animated elements.
var animated := false


## From `casters` (track_casters.gd), in the codes of `stage` (stage.gd), in
## the world of `frame`'s view.
func _init(casters: RefCounted, views: StuntsPlugin.ViewsApi, frame: Dictionary, stage: GDScript) -> void:
	var data: PackedFloat32Array = casters.data
	var low := Vector3(INF, INF, INF)
	var high := -low
	for t in data.size() / 12:
		for k in 3:
			var p := _corner(data, t, k)
			low = low.min(p)
			high = high.max(p)
	var texel := maxf(high.x - low.x, high.y - low.y) / MAX_SIDE
	var columns := ceili((high.x - low.x) / texel) + 2
	var rows := ceili((high.y - low.y) / texel) + 2
	var left := low.x - texel
	var top := high.y + texel
	place = Vector4(left, top, 1.0 / texel, 0.0)
	size = Vector2(columns, rows)
	_viewport = SubViewport.new()
	_viewport.own_world_3d = true
	_viewport.size = Vector2i(columns, rows)
	_viewport.positional_shadow_atlas_size = 0
	_viewport.render_target_update_mode = SubViewport.UPDATE_DISABLED
	var camera := Camera3D.new()
	camera.projection = Camera3D.PROJECTION_ORTHOGONAL
	camera.keep_aspect = Camera3D.KEEP_HEIGHT
	camera.size = rows * texel
	camera.near = 0.0
	camera.far = high.z - low.z + 2.0 * DEPTH_MARGIN
	camera.position = Vector3(left + columns * texel * 0.5, top - rows * texel * 0.5, high.z + DEPTH_MARGIN)
	# black is below every code: no triangle there
	var env := Environment.new()
	env.background_mode = Environment.BG_COLOR
	env.background_color = Color.BLACK
	camera.environment = env
	_viewport.add_child(camera)
	camera.current = true
	_build_groups(data, stage, texel * (0.7071 + EDGE_MARGIN), (low.z + high.z) * 0.5)
	placed = views.add_node(frame, _viewport)
	if not placed:
		_viewport.free()
		return
	texture = _viewport.get_texture()


## Shows the groups standing now (sign slot standing, pose shown) and draws
## the map once.
func draw(standing: Callable, pose: int) -> void:
	for group: Array in _groups:
		var tag: int = group[1]
		(group[2] as MeshInstance3D).visible = standing.call(group[0]) and (tag == 0 or tag - 1 == pose)
	_viewport.render_target_update_mode = SubViewport.UPDATE_ONCE


func free_map() -> void:
	if is_instance_valid(_viewport):
		_viewport.queue_free()


## One mesh per (sign slot, pose tag): its triangles, then their edges'
## bands at depth `middle`, `reach` out from each edge.
func _build_groups(data: PackedFloat32Array, stage: GDScript, reach: float, middle: float) -> void:
	var by_key := {}
	for t in data.size() / 12:
		var key := Vector2i(int(data[t * 12 + 6]), int(data[t * 12 + 7]))
		if not by_key.has(key):
			by_key[key] = PackedInt32Array()
		by_key[key].append(t)
	var opaque := ShaderMaterial.new()
	opaque.shader = Shader.new()
	opaque.shader.code = _OPAQUE
	var bands := ShaderMaterial.new()
	bands.shader = Shader.new()
	bands.shader.code = _BANDS
	var edge_colour: Color = stage.id_code(stage.EDGE)
	for key: Vector2i in by_key:
		var faces := PackedVector3Array()
		var face_colours := PackedColorArray()
		var strips := PackedVector3Array()
		for t: int in by_key[key]:
			var colour: Color = stage.id_code(t + 1)
			for k in 3:
				faces.append(_corner(data, t, k))
				face_colours.append(colour)
				_add_band(_corner(data, t, k), _corner(data, t, (k + 1) % 3), reach, middle, strips)
		var strip_colours := PackedColorArray()
		strip_colours.resize(strips.size())
		strip_colours.fill(edge_colour)
		var mesh := ArrayMesh.new()
		_add_surface(mesh, faces, face_colours, opaque)
		_add_surface(mesh, strips, strip_colours, bands)
		var node := MeshInstance3D.new()
		node.mesh = mesh
		_viewport.add_child(node)
		_groups.append([key.x, key.y, node])
		animated = animated or key.y > 0


static func _add_surface(mesh: ArrayMesh, points: PackedVector3Array, colours: PackedColorArray, material: Material) -> void:
	var arrays := []
	arrays.resize(Mesh.ARRAY_MAX)
	arrays[Mesh.ARRAY_VERTEX] = points
	arrays[Mesh.ARRAY_COLOR] = colours
	mesh.add_surface_from_arrays(Mesh.PRIMITIVE_TRIANGLES, arrays)
	mesh.surface_set_material(mesh.get_surface_count() - 1, material)


## The rectangle round the edge from `a` to `b`, `reach` out on every side.
static func _add_band(a: Vector3, b: Vector3, reach: float, middle: float, out: PackedVector3Array) -> void:
	var along := Vector2(b.x - a.x, b.y - a.y)
	along = along.normalized() * reach if along.length() > 0.0 else Vector2(reach, 0.0)
	var across := Vector2(-along.y, along.x)
	var start := Vector2(a.x, a.y) - along
	var end := Vector2(b.x, b.y) + along
	var corners := [start - across, end - across, end + across, start + across]
	for i: int in [0, 1, 2, 0, 2, 3]:
		out.append(Vector3(corners[i].x, corners[i].y, middle))


## Corner `k` of triangle `t` as (x, y, depth towards the sun).
static func _corner(data: PackedFloat32Array, t: int, k: int) -> Vector3:
	var at := t * 12 + k * 2
	var x := data[at]
	var y := data[at + 1]
	return Vector3(x, y, data[t * 12 + 8] * x + data[t * 12 + 9] * y + data[t * 12 + 10])
