class_name StartTruck
extends RefCounted
## The start truck (shape 111 `truk`): frame.c draws it on the start tile while game_inputmode is 0.
## Its ramp's four vertices (8-11) are rewritten from word_44DCA each frame; the meshes are kept by ramp angle.

var _node: MeshInstance3D
var _shape: StuntsShape
var _meshes: ShapeMesh
var _meshes_by_angle := {}
var _angle := -1


## The truck's position is 36 units to the side and 0x1B6 behind the start tile's centre.
func build(parent: Node3D, data: StuntsData, sim: CarSim, meshes: ShapeMesh) -> void:
	_meshes = meshes
	_shape = data.shapes.get("truk")
	if _shape == null or sim.track_map == null:
		return
	_node = MeshInstance3D.new()
	parent.add_child(_node)
	var vm := sim.track_map.vm
	var angle: int = vm.get_var("track_angle")
	var tile := sim.track_map.gate_tile()
	var x := ((tile.x << 10) + 0x200
			+ BtoVm.multiply_and_scale(BtoVm.sin_fast(angle + 0x100), 0x24)
			+ BtoVm.multiply_and_scale(BtoVm.sin_fast(angle + 0x200), 0x1B6))
	var z := (((29 - tile.y) << 10) + 0x200
			+ BtoVm.multiply_and_scale(BtoVm.cos_fast(angle + 0x100), 0x24)
			+ BtoVm.multiply_and_scale(BtoVm.cos_fast(angle + 0x200), 0x1B6))
	var hill := TrackMap.PLATEAU_HEIGHT if vm.get_byte("hillFlag") != 0 else 0
	_node.position = Vector3(x, hill, -z) * ShapeMesh.SCALE
	_node.rotation.y = -TAU * float(angle) / 1024.0


func update(sim: CarSim) -> void:
	if _node == null:
		return
	_node.visible = sim.input_mode == 0
	if not _node.visible or _angle == sim.ramp_angle:
		return
	_angle = sim.ramp_angle
	if not _meshes_by_angle.has(_angle):
		var c := BtoVm.multiply_and_scale(BtoVm.cos_fast(_angle), 0x24)
		var z := BtoVm.multiply_and_scale(BtoVm.sin_fast(_angle), 0x24) + 0x38
		for i in 4:
			var v := _shape.verts[8 + i]
			v.x = (c - 0x24) if i < 2 else (0x24 - c)
			v.z = z
			_shape.verts[8 + i] = v
		_meshes_by_angle[_angle] = _meshes.build(_shape, mini(_angle >> 6, 3))
	_node.mesh = _meshes_by_angle[_angle]
