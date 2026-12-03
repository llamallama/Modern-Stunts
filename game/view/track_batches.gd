class_name TrackBatches
extends RefCounted
## The track's drawings in batches: one MultiMeshInstance3D for each mesh and
## material, drawn in one call, with its drawings in the order of their keys.

class Batch:
	var node: MultiMeshInstance3D
	## Drawing key -> the 12 floats of its transform (floats_of).
	var members := {}

var _parent: Node3D
## [mesh, material] -> Batch.
var _batches := {}
var _changed := {}


func _init(parent: Node3D) -> void:
	_parent = parent


## A transform as MultiMesh.buffer holds it: basis rows, each with its origin.
static func floats_of(at: Transform3D) -> PackedFloat32Array:
	var b := at.basis
	return PackedFloat32Array([b.x.x, b.y.x, b.z.x, at.origin.x, b.x.y, b.y.y, b.z.y, at.origin.y, b.x.z, b.y.z, b.z.z, at.origin.z])


## A null material leaves the mesh's own.
func add(mesh: Mesh, material: Material, key: int, floats: PackedFloat32Array) -> void:
	var id := [mesh, material]
	if not _batches.has(id):
		_batches[id] = _new_batch(mesh, material)
	(_batches[id] as Batch).members[key] = floats
	_changed[id] = true


func remove(mesh: Mesh, material: Material, key: int) -> void:
	var id := [mesh, material]
	(_batches[id] as Batch).members.erase(key)
	_changed[id] = true


## Hands the batches that changed since the last flush to the renderer.
func flush() -> void:
	for id: Array in _changed:
		var batch: Batch = _batches[id]
		var keys := batch.members.keys()
		keys.sort()
		var floats := PackedFloat32Array()
		for key: int in keys:
			floats.append_array(batch.members[key])
		var multimesh := batch.node.multimesh
		if multimesh.instance_count != keys.size():
			multimesh.instance_count = keys.size()
		if not keys.is_empty():
			multimesh.buffer = floats
		batch.node.visible = not keys.is_empty()
	_changed.clear()


## Frees every batch's node.
func clear() -> void:
	for id: Array in _batches:
		var node: MultiMeshInstance3D = (_batches[id] as Batch).node
		if is_instance_valid(node):
			node.free()
	_batches.clear()
	_changed.clear()


func _new_batch(mesh: Mesh, material: Material) -> Batch:
	var multimesh := MultiMesh.new()
	multimesh.transform_format = MultiMesh.TRANSFORM_3D
	multimesh.mesh = mesh
	var batch := Batch.new()
	batch.node = MultiMeshInstance3D.new()
	batch.node.multimesh = multimesh
	batch.node.material_override = material
	ViewRegistry.put_on_layer(batch.node, ViewRegistry.LAYER_TRACK)
	_parent.add_child(batch.node)
	return batch
