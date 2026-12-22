class_name TrackDecals
extends RefCounted
## Plugins' decals on track faces and the ground (views.add_track_decals).
## A decal hides with its face. A texture holds each drawing's culling state.

## A decal's drawing index for the ground.
const GROUND := -1
## The state texture's texels per row.
const STATE_WIDTH := 256
## Design choice: the side of the square whose decals make one mesh, so that
## the engine leaves out the squares beside and behind the camera.
const BLOCK := 10.0 * TrackView.TILE
## The ground's decals where no drawing covers the ground, below the horizon
## line as the sky's ground (SkyView); `horizon_known` once that draws.
const GROUND_SHADER := """
shader_type spatial;
render_mode unshaded, cull_disabled, depth_draw_never, shadows_disabled;
uniform bool horizon_known = false;
varying vec3 shade_world;
varying vec3 shade_eye;
DECLARE
void vertex() {
	shade_world = (MODEL_MATRIX * vec4(VERTEX, 1.0)).xyz;
	shade_eye = shade_world - INV_VIEW_MATRIX[3].xyz;
	POSITION = PROJECTION_MATRIX * (MODELVIEW_MATRIX * vec4(VERTEX, 1.0));
	POSITION.x *= STRETCH;
	// depth 0, the far plane: the depth test passes only where nothing drew
	POSITION.z = -POSITION.w;
}
void fragment() {
	if (horizon_known && horizon_above(horizon_offset(FRAGCOORD.xy)) > 0.0)
		discard;
	vec3 colour = COLOR.rgb;
	vec3 world = shade_world;
	vec3 eye = shade_eye;
	vec3 facing = vec3(0.0, 1.0, 0.0);
	SHADE
	ALBEDO = colour;
}
"""

## Decal id -> {owner, nodes}, a node per material and block that has decals.
var _sets := {}
var ground_material := ShaderMaterial.new()
## Per drawing a texel (far looking down, far looking up, drawn, rotation),
## then per look a row of each rotation's far sector + 1 (DECAL_CULLING).
var _materials: Array[ShaderMaterial] = []
var _shading := DrawingShading.Materials.new()
var _state: Image
var _state_texture := ImageTexture.new()
var _state_changed := false
var _sectors_row := 0
var _parent: Node3D
## The scenery that holds these decals, weak so that both can be freed.
var _scenery_ref: WeakRef


## The decals of one square: those on [plain, hatched] faces, and the ground's.
class Block:
	var faces: Array[Dictionary] = [TrackMesh.empty_arrays(), TrackMesh.empty_arrays()]
	var ground := PackedVector3Array()
	var ground_colours := PackedColorArray()


func _init(parent: Node3D, scenery: TrackScenery) -> void:
	_parent = parent
	_scenery_ref = weakref(scenery)
	_set_ground_shading({}, {}, 0)
	# the opaque drawings draw by priority: these last, after the sky's ground
	ground_material.render_priority = Material.RENDER_PRIORITY_MAX
	for dithered in [false, true]:
		var material := ShaderMaterial.new()
		var kind := DrawingShading.Kind.HATCHED if dithered else DrawingShading.Kind.FACES
		_shading.keep(material, TrackMesh.face_code(dithered, TrackMesh.DECAL_CULLING), kind)
		material.set_shader_parameter("drawing_state", _state_texture)
		# drawn first, a decal keeps the face under it from being drawn there
		material.render_priority = Material.RENDER_PRIORITY_MIN
		if dithered:
			material.set_shader_parameter("hatch_masks", PackedInt32Array(MaterialColors.PATTERN_MASK))
		_materials.append(material)


## The decals take the shading `stage` and `surface` as the faces under them
## do (TrackMesh), and on the ground as the sky's ground does (SkyView).
func set_shading(stage: Dictionary, surface: Dictionary, seat: int) -> void:
	_shading.set_shading(stage, surface, seat)
	_set_ground_shading(DrawingShading.on_ground(stage), DrawingShading.on_ground(surface), seat)


func _set_ground_shading(stage: Dictionary, surface: Dictionary, seat: int) -> void:
	ground_material.shader = DrawingShading.shader(GROUND_SHADER.replace("STRETCH", ShapeMesh.H_STRETCH) \
		.replace("SHADE", SkyView.ground_shade(stage, surface)) \
		.replace("DECLARE", SkyView.HORIZON_CODE + DrawingShading.declare(stage, seat, surface)))


## The renderer that draws the faces the decals lie on.
func meshes() -> TrackMesh:
	return _scenery().meshes()


func _scenery() -> TrackScenery:
	return _scenery_ref.get_ref()


func has(decal_id: String) -> bool:
	return _sets.has(decal_id)


func owner_of(decal_id: String) -> String:
	return _sets[decal_id]["owner"] if _sets.has(decal_id) else ""


## Set `decal_id` of `owner`: each decal {drawing, face, polygon, colour} as
## views.add_track_decals checked it.
func add(decal_id: String, owner: String, decals: Array) -> void:
	if _state == null:
		_build_state()
	var drawings := _scenery().drawings()
	var faces := {}
	var blocks := {}
	for decal: Dictionary in decals:
		var index: int = decal["drawing"]
		var polygon: PackedVector3Array = decal["polygon"]
		var colour: Color = decal["colour"]
		var at := Vector2i((Vector2(polygon[0].x, polygon[0].z) / BLOCK).floor())
		if not blocks.has(at):
			blocks[at] = Block.new()
		var block: Block = blocks[at]
		if index == GROUND:
			for k in range(1, polygon.size() - 1):
				block.ground.append_array([polygon[0], polygon[k], polygon[k + 1]])
				block.ground_colours.append_array([colour, colour, colour])
			continue
		var key := Vector2i(index, decal["face"])
		if not faces.has(key):
			var drawing: Dictionary = drawings[index]
			var face := meshes().decal_face(drawing["shape_name"], drawing["paint"], key.y)
			faces[key] = _scene_face(face, drawing["transform"], index)
		_add_polygon(block.faces, faces[key], polygon, colour)
	var nodes: Array[MeshInstance3D] = []
	for block: Block in blocks.values():
		for kind in 2:
			if not block.faces[kind].verts.is_empty():
				nodes.append(_new_node(_materials[kind]))
				TrackMesh.add_surface(nodes[-1].mesh, block.faces[kind], _materials[kind])
		if not block.ground.is_empty():
			var surface := []
			surface.resize(Mesh.ARRAY_MAX)
			surface[Mesh.ARRAY_VERTEX] = block.ground
			surface[Mesh.ARRAY_COLOR] = block.ground_colours
			nodes.append(_new_node(ground_material))
			nodes[-1].mesh.add_surface_from_arrays(Mesh.PRIMITIVE_TRIANGLES, surface)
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
	var state := _scenery().decal_state(index)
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
	var scenery := _scenery()
	var count := scenery.drawings().size()
	_sectors_row = (count + STATE_WIDTH - 1) / STATE_WIDTH
	_state = Image.create(STATE_WIDTH, _sectors_row + TrackScenery.Look.size(), false, Image.FORMAT_RGBA8)
	for index in count:
		moved(index)
	for r in scenery.rotation_count():
		for look: int in TrackScenery.Look.values():
			set_sector(r, scenery.far_sector(r, look), look)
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
	return node


## A decal cut by each flat part that `face` is drawn in (_scene_face), and
## moved onto it, into the [plain, hatched] arrays.
static func _add_polygon(pair: Array[Dictionary], face: Dictionary, polygon: PackedVector3Array, colour: Color) -> void:
	var arrays: Dictionary = pair[1 if face.dithered else 0]
	colour.a = face.alpha
	var normal: Vector3 = face.normal
	var across: Basis = face.across
	var flat := PackedVector2Array()
	for p in polygon:
		flat.append(_across(across, p))
	for part: PackedVector3Array in face.parts:
		var plane := Plane(part[0], part[1], part[2])
		var outline := PackedVector2Array()
		for p in part:
			outline.append(_across(across, p))
		for piece in Geometry2D.intersect_polygons(flat, outline):
			var on_face := PackedVector3Array()
			for q in piece:
				var point := across.x * q.x + across.y * q.y
				on_face.append(point + normal * (plane.d - plane.normal.dot(point)) / plane.normal.dot(normal))
			_add_piece(arrays, face, on_face, Geometry2D.triangulate_polygon(piece), colour)


## `p` across `across`'s normal (its z), in its x and y.
static func _across(across: Basis, p: Vector3) -> Vector2:
	return Vector2(across.x.dot(p), across.y.dot(p))


## A piece on a face's flat part, drawn as `triangles` of its corners.
static func _add_piece(arrays: Dictionary, face: Dictionary, on_face: PackedVector3Array, triangles: PackedInt32Array, colour: Color) -> void:
	for i in triangles:
		arrays.verts.append(on_face[i])
	var corners := triangles.size()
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
## `at`: its flat parts, planes, and parent's corner and side (DECAL_CULLING).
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
	var parts: Array[PackedVector3Array] = []
	for part: PackedVector3Array in local.parts:
		parts.append(at * part)
	return {"normal": scene_normal, "parts": parts, "across": TrackMesh.axes_across(scene_normal),
		"dithered": local.dithered, "alpha": local.alpha, "uv": local.uv,
		"uv2": Vector2(uv2.x, scene_side.dot(at * on_plane)),
		"c0": PackedFloat32Array([scene_side.x, scene_side.y, scene_side.z, c0[3]]),
		"c1": PackedFloat32Array([parent.x, parent.y, parent.z, c1[3] + TrackMesh.DRAWING_UNIT * index]),
		"c2": PackedFloat32Array([parent_side.x, parent_side.y, parent_side.z, c2[3]]),
		"c3": PackedFloat32Array(local.c3), "repeated": {}}
