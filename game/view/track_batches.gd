class_name TrackBatches
extends RefCounted
## The track's drawings in batches: one MultiMeshInstance3D for each id and
## look, drawn in one call, with its drawings in the order of their keys. Only
## the shown look's nodes are visible.

class Batch:
	## Per look: the node that draws its drawings, with its own material.
	var nodes: Array[MultiMeshInstance3D] = []
	## Per look: the drawings' keys, sorted.
	var keys: Array[PackedInt32Array] = []
	## Per look: their floats in key order, as MultiMesh.buffer takes.
	var buffers: Array[PackedFloat32Array] = []
	## Per look: false hides the batch whatever its members.
	var shown: Array[bool] = []

## The floats of one drawing in a buffer, as floats_of gives them.
const FLOATS := 12

var _parent: Node3D
var _looks: int
var _look := 0
## Id -> Batch; an id is an Array that names one mesh's batch.
var _batches := {}
## Per look: the ids of the batches whose node still draws older drawings.
var _changed: Array[Dictionary] = []


func _init(parent: Node3D, looks := 1) -> void:
	_parent = parent
	_looks = looks
	for look in looks:
		_changed.append({})


## A transform as MultiMesh.buffer holds it: basis rows, each with its origin.
static func floats_of(at: Transform3D) -> PackedFloat32Array:
	var b := at.basis
	return PackedFloat32Array([b.x.x, b.y.x, b.z.x, at.origin.x, b.x.y, b.y.y, b.z.y, at.origin.y, b.x.z, b.y.z, b.z.z, at.origin.z])


## True when this made batch `id`, which draws `mesh` with its own material.
func add(id: Array, mesh: Mesh, key: int, floats: PackedFloat32Array, look := 0) -> bool:
	var made := not _batches.has(id)
	if made:
		_batches[id] = _new_batch(mesh)
	var batch: Batch = _batches[id]
	var keys := batch.keys[look]
	var buffer := batch.buffers[look]
	var i := keys.bsearch(key)
	var after := i * FLOATS
	if i < keys.size() and keys[i] == key:
		after += FLOATS
	else:
		keys.insert(i, key)
	batch.buffers[look] = buffer.slice(0, i * FLOATS) + floats + buffer.slice(after)
	_changed[look][id] = true
	return made


func remove(id: Array, key: int, look := 0) -> void:
	var batch: Batch = _batches[id]
	var keys := batch.keys[look]
	var i := keys.bsearch(key)
	if i == keys.size() or keys[i] != key:
		return
	keys.remove_at(i)
	var buffer := batch.buffers[look]
	batch.buffers[look] = buffer.slice(0, i * FLOATS) + buffer.slice((i + 1) * FLOATS)
	_changed[look][id] = true


## Null draws the mesh's own material.
func set_material(id: Array, material: Material, look := 0) -> void:
	var node := (_batches[id] as Batch).nodes[look]
	if node.material_override != material:
		node.material_override = material


func set_shown(id: Array, shown: bool, look := 0) -> void:
	var batch: Batch = _batches[id]
	batch.shown[look] = shown
	_show(batch, look)


## materials[look] for each look; null draws the mesh's own material.
func set_materials(id: Array, materials: Array) -> void:
	for look in _looks:
		set_material(id, materials[look], look)


## shown[look] for each look.
func set_shown_looks(id: Array, shown: Array) -> void:
	for look in _looks:
		set_shown(id, shown[look], look)


## Hands the shown look's drawings that changed since the last flush to the
## renderer.
func flush() -> void:
	var changed := _changed[_look]
	for id: Array in changed:
		_upload(_batches[id], _look)
	changed.clear()


## Hides the other look's nodes and shows `look`'s, with its latest drawings.
func show_look(look: int) -> void:
	if look == _look:
		return
	var old := _look
	_look = look
	for id: Array in _batches:
		_show(_batches[id], old)
	flush()
	for id: Array in _batches:
		_show(_batches[id], look)


## Frees every batch's node.
func clear() -> void:
	for id: Array in _batches:
		for node in (_batches[id] as Batch).nodes:
			if is_instance_valid(node):
				node.free()
	_batches.clear()
	for changed in _changed:
		changed.clear()


## A node shows while its look is shown, its batch is, and it has drawings.
func _show(batch: Batch, look: int) -> void:
	batch.nodes[look].visible = look == _look and batch.shown[look] and not batch.keys[look].is_empty()


func _upload(batch: Batch, look: int) -> void:
	var floats := batch.buffers[look]
	var count := floats.size() / FLOATS
	var multimesh := batch.nodes[look].multimesh
	if multimesh.instance_count != count:
		multimesh.instance_count = count
	if count > 0:
		multimesh.buffer = floats
	_show(batch, look)


func _new_batch(mesh: Mesh) -> Batch:
	var batch := Batch.new()
	for look in _looks:
		var multimesh := MultiMesh.new()
		multimesh.transform_format = MultiMesh.TRANSFORM_3D
		multimesh.mesh = mesh
		var node := MultiMeshInstance3D.new()
		node.multimesh = multimesh
		node.visible = false
		ViewRegistry.put_on_layer(node, ViewRegistry.LAYER_TRACK)
		_parent.add_child(node)
		batch.nodes.append(node)
		batch.keys.append(PackedInt32Array())
		batch.buffers.append(PackedFloat32Array())
		batch.shown.append(true)
	return batch
