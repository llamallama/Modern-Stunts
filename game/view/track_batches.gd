class_name TrackBatches
extends RefCounted
## The track's drawings in batches: one MultiMeshInstance3D for each id, drawn
## in one call, with its drawings in the order of their keys. A batch keeps its
## drawings for each look and draws the shown look's.

class Batch:
	var node: MultiMeshInstance3D
	## Per look: drawing key -> the 12 floats of its transform (floats_of).
	var members: Array[Dictionary] = []
	## Per look: the members' floats in key order, as MultiMesh.buffer takes.
	var buffers: Array[PackedFloat32Array] = []
	## False hides the batch whatever its members.
	var shown := true

var _parent: Node3D
var _looks: int
var _look := 0
## Id -> Batch; an id is an Array that names one mesh's batch.
var _batches := {}
## Per look: the ids of the batches whose members changed since the last flush.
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
	(_batches[id] as Batch).members[look][key] = floats
	_changed[look][id] = true
	return made


func remove(id: Array, key: int, look := 0) -> void:
	(_batches[id] as Batch).members[look].erase(key)
	_changed[look][id] = true


## Null draws the mesh's own material.
func set_material(id: Array, material: Material) -> void:
	(_batches[id] as Batch).node.material_override = material


func set_shown(id: Array, shown: bool) -> void:
	var batch: Batch = _batches[id]
	batch.shown = shown
	batch.node.visible = shown and not batch.members[_look].is_empty()


## Rebuilds the buffers whose drawings changed since the last flush and hands
## the shown look's to the renderer.
func flush() -> void:
	for look in _looks:
		for id: Array in _changed[look]:
			var batch: Batch = _batches[id]
			var members := batch.members[look]
			var keys := members.keys()
			keys.sort()
			var floats := PackedFloat32Array()
			for key: int in keys:
				floats.append_array(members[key])
			batch.buffers[look] = floats
			if look == _look:
				_upload(batch)
		_changed[look].clear()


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
	for changed in _changed:
		changed.clear()


func _upload(batch: Batch) -> void:
	var floats := batch.buffers[_look]
	var count := floats.size() / 12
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
		batch.members.append({})
		batch.buffers.append(PackedFloat32Array())
	batch.node = MultiMeshInstance3D.new()
	batch.node.multimesh = multimesh
	ViewRegistry.put_on_layer(batch.node, ViewRegistry.LAYER_TRACK)
	_parent.add_child(batch.node)
	return batch
