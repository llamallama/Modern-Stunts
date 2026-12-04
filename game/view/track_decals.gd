class_name TrackDecals
extends RefCounted
## Plugins' decals on track faces and the ground (views.add_track_decals).
## A decal hides with its face. A texture holds each drawing's culling state.

## A decal's drawing index for the ground.
const GROUND := -1
## The state texture's texels per row.
const STATE_WIDTH := 256
## The ground's decals one depth step in front of the far plane (depth 0 in
## the Compatibility renderer), so any drawing covers them; a design choice.
const GROUND_DEPTH := 1.0 / 1048576.0

## The ground's decals where no drawing covers the ground and below the
## horizon line, as the sky's ground (SkyView); `horizon_known` once it draws.
const GROUND_SHADER := """
shader_type spatial;
render_mode unshaded, cull_disabled, shadows_disabled;
uniform bool horizon_known = false;
%s
void vertex() {
	POSITION = PROJECTION_MATRIX * (MODELVIEW_MATRIX * vec4(VERTEX, 1.0));
	POSITION.x *= %s;
	POSITION.z = (2.0 * %s - 1.0) * POSITION.w;
}
void fragment() {
	if (horizon_known && horizon_above(horizon_offset(FRAGCOORD.xy)) > 0.0)
		discard;
	ALBEDO = COLOR.rgb;
}
"""

## Decal id -> {owner, nodes: [plain, hatched, ground]}.
var _sets := {}
var ground_material := ShaderMaterial.new()
## Per drawing a texel (far looking down, far looking up, drawn, rotation),
## then per look a row of each rotation's far sector + 1 (DECAL_CULLING).
var _materials: Array[ShaderMaterial] = []
var _state: Image
var _state_texture := ImageTexture.new()
var _state_changed := false
var _sectors_row := 0
var _parent: Node3D
var _scenery: TrackScenery


func _init(parent: Node3D, scenery: TrackScenery) -> void:
	_parent = parent
	_scenery = scenery
	ground_material.shader = DrawingShading.shader(GROUND_SHADER % [SkyView.HORIZON_CODE, ShapeMesh.H_STRETCH, str(GROUND_DEPTH)])
	for dithered in [false, true]:
		var material := ShaderMaterial.new()
		material.shader = DrawingShading.shader(TrackMesh.face_code(dithered, TrackMesh.DECAL_CULLING))
		material.set_shader_parameter("drawing_state", _state_texture)
		if dithered:
			material.set_shader_parameter("hatch_masks", PackedInt32Array(MaterialColors.PATTERN_MASK))
		_materials.append(material)


## The renderer that draws the faces the decals lie on.
func meshes() -> TrackMesh:
	return _scenery.meshes()


func has(decal_id: String) -> bool:
	return _sets.has(decal_id)


func owner_of(decal_id: String) -> String:
	return _sets[decal_id]["owner"] if _sets.has(decal_id) else ""


## Set `decal_id` of `owner`: each decal {drawing, face, polygon, colour} as
## views.add_track_decals checked it.
func add(decal_id: String, owner: String, decals: Array) -> void:
	if _state == null:
		_build_state()
	var drawings := _scenery.drawings()
	var faces := {}
	var arrays: Array[Dictionary] = [TrackMesh.empty_arrays(), TrackMesh.empty_arrays()]
	var ground := {"verts": PackedVector3Array(), "colors": PackedColorArray()}
	for decal: Dictionary in decals:
		var index: int = decal["drawing"]
		var polygon: PackedVector3Array = decal["polygon"]
		var colour: Color = decal["colour"]
		if index == GROUND:
			for k in range(1, polygon.size() - 1):
				ground.verts.append_array([polygon[0], polygon[k], polygon[k + 1]])
				ground.colors.append_array([colour, colour, colour])
			continue
		var key := Vector2i(index, decal["face"])
		if not faces.has(key):
			var drawing: Dictionary = drawings[index]
			var face := meshes().decal_face(drawing["shape_name"], drawing["paint"], key.y)
			faces[key] = _scene_face(face, drawing["transform"], index)
		_add_fan(arrays, faces[key], polygon, colour)
	var nodes: Array[MeshInstance3D] = []
	for kind in 2:
		nodes.append(_new_node(_materials[kind]))
		if not arrays[kind].verts.is_empty():
			TrackMesh.add_surface(nodes[kind].mesh, arrays[kind], _materials[kind])
	nodes.append(_new_node(ground_material))
	if not ground.verts.is_empty():
		var surface := []
		surface.resize(Mesh.ARRAY_MAX)
		surface[Mesh.ARRAY_VERTEX] = ground.verts
		surface[Mesh.ARRAY_COLOR] = ground.colors
		nodes[2].mesh.add_surface_from_arrays(Mesh.PRIMITIVE_TRIANGLES, surface)
	_sets[decal_id] = {"owner": owner, "nodes": nodes}


func remove(decal_id: String) -> void:
	if not _sets.has(decal_id):
		return
	for node: MeshInstance3D in _sets[decal_id]["nodes"]:
		node.queue_free()
	_sets.erase(decal_id)


func set_shown(decal_id: String, shown: bool) -> void:
	if _sets.has(decal_id):
		for node: MeshInstance3D in _sets[decal_id]["nodes"]:
			node.visible = shown


func remove_owner(owner: String) -> void:
	for decal_id: String in _sets.keys():
		if _sets[decal_id]["owner"] == owner:
			remove(decal_id)


## Drawing `index` changed how the view culls it (TrackScenery).
func moved(index: int) -> void:
	if _state == null:
		return
	var state := _scenery.decal_state(index)
	_state.set_pixel(index % STATE_WIDTH, index / STATE_WIDTH, Color8(state.x, state.y, state.z, state.w))
	_state_changed = true


## Rotation r's far drawings in `look` now cull for view sector `sector`.
func set_sector(r: int, sector: int, look: int) -> void:
	if _state == null:
		return
	_state.set_pixel(r, _sectors_row + look, Color8(sector + 1, 0, 0))
	_state_changed = true


func show_look(look: int) -> void:
	for material in _materials:
		material.set_shader_parameter("look", look)


## Sends the culling states that changed since the last flush.
func flush() -> void:
	if _state_changed:
		_state_texture.update(_state)
		_state_changed = false


func clear() -> void:
	for decal_id: String in _sets.keys():
		remove(decal_id)
	_state = null


## Every drawing's culling state and every rotation's far sector, now.
func _build_state() -> void:
	var count := _scenery.drawings().size()
	_sectors_row = (count + STATE_WIDTH - 1) / STATE_WIDTH
	_state = Image.create(STATE_WIDTH, _sectors_row + TrackScenery.Look.size(), false, Image.FORMAT_RGBA8)
	for index in count:
		moved(index)
	for r in _scenery.rotation_count():
		for look: int in TrackScenery.Look.values():
			set_sector(r, _scenery.far_sector(r, look), look)
	_state_texture.set_image(_state)
	_state_changed = false
	for material in _materials:
		material.set_shader_parameter("sectors_row", _sectors_row)


## On layer 1, which depth cameras leave out: a decal is no caster.
func _new_node(material: Material) -> MeshInstance3D:
	var node := MeshInstance3D.new()
	node.mesh = ArrayMesh.new()
	node.material_override = material
	node.layers = ViewRegistry.layer_bit(1)
	_parent.add_child(node)
	# its faces cull one by one in the shader, never as a box
	RenderingServer.instance_set_ignore_culling(node.get_instance(), true)
	return node


## A decal's triangles, fanned from its first corner and moved onto `face`
## as drawn (_scene_face), into the [plain, hatched] arrays.
static func _add_fan(pair: Array[Dictionary], face: Dictionary, polygon: PackedVector3Array, colour: Color) -> void:
	var arrays: Dictionary = pair[1 if face.dithered else 0]
	colour.a = face.alpha
	var normal: Vector3 = face.normal
	var on_face := PackedVector3Array()
	for p in polygon:
		on_face.append(p - normal * (normal.dot(p) - face.offset))
	for k in range(1, on_face.size() - 1):
		arrays.verts.append_array([on_face[0], on_face[k], on_face[k + 1]])
	var corners := 3 * (on_face.size() - 2)
	var repeated := _repeated(face, corners)
	var colours := PackedColorArray()
	colours.resize(corners)
	colours.fill(colour)
	arrays.colors.append_array(colours)
	for key: String in ["uvs", "uv2s", "c0", "c1", "c2", "c3"]:
		arrays[key].append_array(repeated[key])


## `face`'s attributes for `corners` corners, made once per count.
static func _repeated(face: Dictionary, corners: int) -> Dictionary:
	var made: Dictionary = face.repeated
	if not made.has(corners):
		var uvs := PackedVector2Array()
		uvs.resize(corners)
		uvs.fill(face.uv)
		var uv2s := PackedVector2Array()
		uv2s.resize(corners)
		uv2s.fill(face.uv2)
		var out := {"uvs": uvs, "uv2s": uv2s}
		for key: String in ["c0", "c1", "c2", "c3"]:
			var four: PackedFloat32Array = face[key]
			var values := PackedFloat32Array()
			for i in corners:
				values.append_array(four)
			out[key] = values
		made[corners] = out
	return made[corners]


## TrackMesh.decal_face's face of drawing `index` moved into the scene by
## `at`: its planes, and its parent's corner and side, as DECAL_CULLING reads.
static func _scene_face(local: Dictionary, at: Transform3D, index: int) -> Dictionary:
	var normals := at.basis.inverse().transposed()
	var normal: Vector3 = local.normal
	var c0: Array = local.c0
	var c1: Array = local.c1
	var c2: Array = local.c2
	var side := Vector3(c0[0], c0[1], c0[2])
	var parent := at * Vector3(c1[0], c1[1], c1[2])
	var parent_side := normals * Vector3(c2[0], c2[1], c2[2])
	var uv2: Vector2 = local.uv2
	var on_plane := side * uv2.y / side.length_squared() if side != Vector3.ZERO else Vector3.ZERO
	var scene_side := normals * side
	var scene_normal := (normals * normal).normalized()
	return {"normal": scene_normal, "offset": scene_normal.dot(at * (normal * local.offset)),
		"dithered": local.dithered, "alpha": local.alpha, "uv": local.uv,
		"uv2": Vector2(uv2.x, scene_side.dot(at * on_plane)),
		"c0": PackedFloat32Array([scene_side.x, scene_side.y, scene_side.z, c0[3]]),
		"c1": PackedFloat32Array([parent.x, parent.y, parent.z, c1[3] + 2.0 * index]),
		"c2": PackedFloat32Array([parent_side.x, parent_side.y, parent_side.z, c2[3]]),
		"c3": PackedFloat32Array(local.c3), "repeated": {}}
