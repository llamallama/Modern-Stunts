class_name TrackBatches
extends RefCounted
## The track's drawings in batches: one MultiMeshInstance3D for each id, drawn
## in one call, with its drawings in the order of their keys. A batch keeps its
## drawings for each look and draws the shown look's.

class Batch:
	var node: MultiMeshInstance3D
	## Per look: the drawings' keys, sorted.
	var keys: Array[PackedInt32Array] = []
	## Per look: their floats in key order, as MultiMesh.buffer takes.
	var buffers: Array[PackedFloat32Array] = []
	## False hides the batch whatever its members.
	var shown := true

## The floats of one drawing in a buffer, as floats_of gives them.
const FLOATS := 12

var _parent: Node3D
var _looks: int
var _look := 0
## Id -> Batch; an id is an Array that names one mesh's batch.
var _batches := {}
## The ids of the batches whose shown look changed since the last flush.
var _changed := {}


func _init(parent: Node3D, looks := 1) -> void:
	_parent = parent
	_looks = looks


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
	_mark(id, look)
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
	_mark(id, look)


## Null draws the mesh's own material.
func set_material(id: Array, material: Material) -> void:
	(_batches[id] as Batch).node.material_override = material


func set_shown(id: Array, shown: bool) -> void:
	var batch: Batch = _batches[id]
	batch.shown = shown
	batch.node.visible = shown and not batch.keys[_look].is_empty()


## Hands the shown look's buffers that changed since the last flush to the
## renderer.
func flush() -> void:
	for id: Array in _changed:
		_upload(_batches[id])
	_changed.clear()


## Draws every batch's drawings of `look`; call it after flush.
func show_look(look: int) -> void:
	if look == _look:
		return
	var old := _look
	_look = look
	for id: Array in _batches:
		var batch: Batch = _batches[id]
		if batch.buffers[look] != batch.buffers[old]:
			_upload(batch)


## Frees every batch's node.
func clear() -> void:
	for id: Array in _batches:
		var node: MultiMeshInstance3D = (_batches[id] as Batch).node
		if is_instance_valid(node):
			node.free()
	_batches.clear()
	_changed.clear()


func _mark(id: Array, look: int) -> void:
	if look == _look:
		_changed[id] = true


func _upload(batch: Batch) -> void:
	var floats := batch.buffers[_look]
	var count := floats.size() / FLOATS
	var multimesh := batch.node.multimesh
	if multimesh.instance_count != count:
		multimesh.instance_count = count
	if count > 0:
		multimesh.buffer = floats
	batch.node.visible = batch.shown and count > 0


func _new_batch(mesh: Mesh) -> Batch:
	var multimesh := MultiMesh.new()
	multimesh.transform_format = MultiMesh.TRANSFORM_3D
	multimesh.mesh = mesh
	var batch := Batch.new()
	for look in _looks:
		batch.keys.append(PackedInt32Array())
		batch.buffers.append(PackedFloat32Array())
	batch.node = MultiMeshInstance3D.new()
	batch.node.multimesh = multimesh
	ViewRegistry.put_on_layer(batch.node, ViewRegistry.LAYER_TRACK)
	_parent.add_child(batch.node)
	return batch
