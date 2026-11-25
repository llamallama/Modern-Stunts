class_name StartTruck
extends RefCounted
## The start truck (shape `truk`) on the start tile while input mode is 0.
## Ramp vertices 8-11 of its own copy follow the ramp angle (word_44DCA).

var node: MeshInstance3D
var _shape: StuntsShape
var _meshes: ShapeMesh
var _meshes_by_angle := {}
var _angle := -1


## 0x24 to the side and 0x1B6 behind the start tile's centre; on the other
## side when the cars start swapped.
func build(parent: Node3D, data: StuntsData, race: Race, meshes: ShapeMesh) -> void:
	_meshes = meshes
	var shared: StuntsShape = data.shapes.get("truk")
	if shared == null or race.map == null:
		return
	# a copy: the ramp rewrites its vertices
	_shape = StuntsShape.new()
	_shape.verts = shared.verts.duplicate()
	_shape.num_paints = shared.num_paints
	_shape.classic = shared.classic
	_shape.h3d_scale = shared.h3d_scale
	_shape.h3d_ground = shared.h3d_ground
	_shape.prims = shared.prims
	node = MeshInstance3D.new()
	parent.add_child(node)
	ViewRegistry.put_on_layer(node, ViewRegistry.LAYER_MOVING)
	var vm := race.map.vm
	var angle: int = vm.get_var("track_angle")
	var side := angle + (0x300 if race.starts_swapped() else 0x100)
	var tile := race.map.gate_tile()
	var x := ((tile.x << 10) + 0x200
			+ BtoVm.multiply_and_scale(BtoVm.sin_fast(side), 0x24)
			+ BtoVm.multiply_and_scale(BtoVm.sin_fast(angle + 0x200), 0x1B6))
	var z := (((29 - tile.y) << 10) + 0x200
			+ BtoVm.multiply_and_scale(BtoVm.cos_fast(side), 0x24)
			+ BtoVm.multiply_and_scale(BtoVm.cos_fast(angle + 0x200), 0x1B6))
	var hill := TrackMap.PLATEAU_HEIGHT if vm.get_byte("hillFlag") != 0 else 0
	node.position = Vector3(x, hill, -z) * ShapeMesh.SCALE
	node.rotation.y = -TAU * float(angle) / 1024.0


func shown() -> bool:
	return node != null and node.visible


func update(race: Race) -> void:
	if node == null:
		return
	node.visible = race.state.input_mode == 0
	if not node.visible or _angle == race.ramp_angle:
		return
	_angle = race.ramp_angle
	if not _meshes_by_angle.has(_angle):
		var c := BtoVm.multiply_and_scale(BtoVm.cos_fast(_angle), 0x24)
		var z := BtoVm.multiply_and_scale(BtoVm.sin_fast(_angle), 0x24) + 0x38
		for i in 4:
			var v := _shape.verts[8 + i]
			v.x = (c - 0x24) if i < 2 else (0x24 - c)
			v.z = z
			_shape.verts[8 + i] = v
		_meshes_by_angle[_angle] = _meshes.build(_shape, mini(_angle >> 6, 3))
	node.mesh = _meshes_by_angle[_angle]
