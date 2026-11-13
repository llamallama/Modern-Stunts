class_name DebrisView
extends RefCounted
## The flying pieces of a crashed car or a hit sign, one node per debris slot (Debris.SLOTS).

var _nodes: Array[MeshInstance3D] = []
## The car file's exp0-exp3 meshes: the player's crash pieces (sceneshapes3 4-7).
var _car_meshes: Array[ArrayMesh] = []


## One hidden node per debris slot under `parent`.
func build(parent: Node3D) -> void:
	for i in Debris.SLOTS:
		var piece := MeshInstance3D.new()
		piece.visible = false
		parent.add_child(piece)
		_nodes.append(piece)


## The player's crash pieces: the car file's exp0-exp3.
func load_car_pieces(car_dir: String, car_id: String, meshes: ShapeMesh) -> void:
	for k in 4:
		var piece_shape := StuntsData.load_car_chunk(car_dir, car_id, "exp%d" % k)
		if piece_shape != null:
			_car_meshes.append(meshes.build(piece_shape, 0, false))


## frame.c: a sign's pieces are drawn at the sign plus their offset (>> 6),
## turned like a car by (heading, pitch, roll) = (field_35E, field_32E, field_2FE)
## with the heading negated, in shapes exp0-exp3 (a crashed car's: the car file's).
func update(race: Race, car_node: MeshInstance3D, track_meshes: TrackMesh) -> void:
	var d := race.state.debris
	for i in _nodes.size():
		var node := _nodes[i]
		if d.speed[i] == 0 or d.owner[i] == 1:  # owner 1 is the opponent, who is not here yet
			node.visible = false
			continue
		var offset := Vector3(d.offset[i]) / 64.0
		var base: Vector3
		if d.owner[i] == 0:
			if race.camera.mode == 0:
				# frame.c finds the player's tile only for camera modes other than 0, so the
				# car and its pieces are drawn in the same block and never from inside
				node.visible = false
				continue
			# frame.c: a crashed car's pieces fly relative to the car, in the car file's exp0-exp3
			if d.shape[i] - 4 >= _car_meshes.size():
				node.visible = false
				continue
			node.mesh = _car_meshes[d.shape[i] - 4]
			base = car_node.position / ShapeMesh.SCALE * Vector3(1, 1, -1)
		else:
			node.mesh = track_meshes.get_mesh("exp%d" % d.shape[i], 0)
			base = Vector3(race.map.signs[d.owner[i] - 2].pos)
		var p := base + offset
		node.position = Vector3(p.x, p.y, -p.z) * ShapeMesh.SCALE
		node.basis = Basis(Vector3.UP, d.heading[i] * CarWheels.UNIT) * Basis(Vector3.RIGHT, d.pitch[i] * CarWheels.UNIT) * Basis(Vector3.BACK, -d.roll[i] * CarWheels.UNIT)
		node.visible = true
