class_name DebrisView
extends RefCounted
## The flying pieces of a crashed car or a hit sign, one node per debris slot (Debris.SLOTS).

var _nodes: Array[MeshInstance3D] = []
## The car files' exp0-exp3 meshes: the player's crash pieces (sceneshapes3 4-7) and the opponent's (8-11).
var _car_meshes: Array = [[], []]


## One hidden node per debris slot under `parent`.
func build(parent: Node3D) -> void:
	for i in Debris.SLOTS:
		var piece := MeshInstance3D.new()
		piece.visible = false
		parent.add_child(piece)
		_nodes.append(piece)


## Car `owner`'s crash pieces (0 the player, 1 the opponent): the car file's exp0-exp3 in `paint`.
func load_car_pieces(owner: int, car_dir: String, car_id: String, meshes: ShapeMesh, paint := 0) -> void:
	for k in 4:
		var piece_shape := StuntsData.load_car_chunk(car_dir, car_id, "exp%d" % k)
		if piece_shape != null:
			_car_meshes[owner].append(meshes.build(piece_shape, paint, false))


## frame.c: a sign's pieces are drawn at the sign plus their offset (>> 6),
## turned like a car by (heading, pitch, roll) = (field_35E, field_32E, field_2FE)
## with the heading negated, in shapes exp0-exp3 (a crashed car's: the car file's).
## `car_bodies`: each car's drawn body (car_posWorld1 >> 6, original axes, TrackView.car_body_at).
func update(race: Race, car_nodes: Array[MeshInstance3D], cars_found: Array[bool], track_meshes: TrackMesh, car_bodies: Array[Vector3] = []) -> void:
	var d := race.state.debris
	for i in _nodes.size():
		var node := _nodes[i]
		if d.speed[i] == 0:
			node.visible = false
			continue
		var offset := Vector3(d.offset[i]) / 64.0
		var base: Vector3
		var owner := d.owner[i]
		if owner < 2:
			# frame.c draws a crashed car's pieces in the block of the car's tile, which it finds only when
			# it draws the car (not the car the camera sits in), relative to the car, in its exp0-exp3
			var meshes: Array = _car_meshes[owner]
			if owner >= car_nodes.size() or not cars_found[owner] or d.shape[i] - 4 * (owner + 1) >= meshes.size():
				node.visible = false
				continue
			node.mesh = meshes[d.shape[i] - 4 * (owner + 1)]
			# frame.c: (game_longs + car_posWorld1) >> 6, the body, not the node CarView lowered to the road
			if owner < car_bodies.size():
				base = car_bodies[owner]
			else:
				base = car_nodes[owner].position / ShapeMesh.SCALE * Vector3(1, 1, -1)
		else:
			node.mesh = track_meshes.get_mesh("exp%d" % d.shape[i], 0)
			base = Vector3(race.map.signs[owner - 2].pos)
		var p := base + offset
		node.position = Vector3(p.x, p.y, -p.z) * ShapeMesh.SCALE
		node.basis = Basis(Vector3.UP, d.heading[i] * CarWheels.UNIT) * Basis(Vector3.RIGHT, d.pitch[i] * CarWheels.UNIT) * Basis(Vector3.BACK, -d.roll[i] * CarWheels.UNIT)
		node.visible = true
