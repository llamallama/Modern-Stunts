class_name DebrisView
extends RefCounted
## The flying pieces of a crashed car or a hit sign, one node per debris slot.

var _nodes: Array[MeshInstance3D] = []
## Car files' exp0-exp3: the player's (sceneshapes3 4-7), the opponent's (8-11).
var _car_meshes: Array = [[], []]


func build(parent: Node3D) -> void:
	for i in Debris.SLOTS:
		var piece := MeshInstance3D.new()
		piece.visible = false
		parent.add_child(piece)
		ViewRegistry.put_on_layer(piece, ViewRegistry.LAYER_MOVING)
		_nodes.append(piece)


## The pieces flying now.
func shown() -> Array[Node3D]:
	var out: Array[Node3D] = []
	for node in _nodes:
		if node.visible:
			out.append(node)
	return out


## `owner`: 0 the player, 1 the opponent.
func load_car_pieces(owner: int, car_dir: String, car_id: String, meshes: ShapeMesh, paint := 0) -> void:
	for k in 4:
		var piece_shape := StuntsData.load_car_chunk(car_dir, car_id, "exp%d" % k)
		# null keeps a missing chunk's slot, so the others keep their numbers
		_car_meshes[owner].append(meshes.build(piece_shape, paint, false) if piece_shape != null else null)


## frame.c: pieces at their owner plus offset >> 6, turned by field_35E, _32E,
## _2FE. `car_bodies`: car_posWorld1 >> 6 per car (TrackView.car_body_at).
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
			# frame.c finds the car's tile block only when it draws the car,
			# so pieces of the car the camera sits in are not drawn
			var meshes: Array = _car_meshes[owner]
			if owner >= car_nodes.size() or not cars_found[owner] or d.shape[i] - 4 * (owner + 1) >= meshes.size() \
					or meshes[d.shape[i] - 4 * (owner + 1)] == null:
				node.visible = false
				continue
			node.mesh = meshes[d.shape[i] - 4 * (owner + 1)]
			# frame.c: (game_longs + car_posWorld1) >> 6, not CarView's lowered node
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
