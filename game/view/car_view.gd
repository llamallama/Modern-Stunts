class_name CarView
extends RefCounted
## A car of the race (the player's, the opponent's). It goes through the depth buffer like every other shape, as the HyperVision
## renderer of Chocolate Stunts draws it: a static body mesh (braking swaps the backlight colour),
## and the wheels and the lines that follow them rebuilt when they move.

var node: MeshInstance3D
var shape: StuntsShape
var wheel_shape: CarWheelShape
var ground_offset := 0  # CarGround.offset of the neutral model
var paint := 0  # the paint job (game_playermaterial / game_opponentmaterial)
var _meshes: ShapeMesh
var _depth_meshes: Array[ArrayMesh] = []
var _wheel_mesh := ArrayMesh.new()
var _lines: MeshInstance3D
var _wheel_facing := -1
var _lines_built := false
var _lines_follow_wheels := false  # a line uses one of the wheel vertices 8-31


## A new car node under `parent` for `car_shape`, with its wheels and lines.
func setup(parent: Node, car_shape: StuntsShape, meshes: ShapeMesh, paint_job := 0) -> void:
	_meshes = meshes
	paint = paint_job
	node = MeshInstance3D.new()
	parent.add_child(node)
	shape = car_shape
	ground_offset = CarGround.offset(car_shape)
	wheel_shape = CarWheelShape.new(car_shape)
	_depth_meshes = [meshes.build(car_shape, paint, false), meshes.build(car_shape, paint, true)]
	node.mesh = _depth_meshes[0]
	_wheel_mesh = ArrayMesh.new()
	var wheels := MeshInstance3D.new()
	wheels.mesh = _wheel_mesh
	node.add_child(wheels)
	_lines = MeshInstance3D.new()
	node.add_child(_lines)
	_wheel_facing = -1
	_lines_built = false
	_lines_follow_wheels = false
	for prim in car_shape.prims:
		if prim.type == StuntsShape.PRIM_LINE:
			for index in prim.indices:
				_lines_follow_wheels = _lines_follow_wheels or (index >= CarWheelShape.FIRST_VERT and index < CarWheelShape.FIRST_VERT + CarWheelShape.TOTAL_VERTS)


## Puts the car at `body` (car_posWorld1 >> 6, original axes) turned by `turn`.
func place(body: Vector3, turn: Basis, sim: CarSim) -> void:
	# frame.c: the car shape is at (car_posWorld1 >> 6) minus the camera, the body, not the wheels' ground contact
	node.position = Vector3(body.x, body.y, -body.z) * ShapeMesh.SCALE
	# frame.c gives a car in water (crash state 2) no tile, so it is not drawn from outside
	node.visible = sim.crash_state != 2
	node.basis = turn
	# frame_hires_car_render_offset: the model's lowest point goes to the tire contact plane, then the road bias lower
	var bias := CarGround.surface_bias(sim.surface_whl, sim.wheels.whl1, TrackMap.GRASS)
	node.position += (node.basis * Vector3(0, -ground_offset, 0) - Vector3(0, bias, 0)) * ShapeMesh.SCALE


## Applies the steering and suspension to the car's wheels (vertices 8-31) and redraws what follows them.
func update_wheels(sim: CarSim, camera: Camera3D) -> void:
	if wheel_shape == null:
		return
	var moved := wheel_shape.update(sim.steering_angle, sim.wheels.rc2)
	node.mesh = _depth_meshes[1 if sim.is_braking else 0]
	var facing := _meshes.wheel_facing(shape, node.global_transform, camera)
	if moved or facing != _wheel_facing:
		_wheel_facing = facing
		_meshes.update_wheels(_wheel_mesh, shape, paint, facing)
	# the lines do not depend on the facing, only on the wheel vertices they use
	if not _lines_built or (moved and _lines_follow_wheels):
		_lines_built = true
		_lines.mesh = _meshes.build_lines(shape, paint)
