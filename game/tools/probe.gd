extends SceneTree


func _init() -> void:
	var s: StuntsShape = StuntsData.load_car_shape(OS.get_environment("CARS_DIR"), "TERR")
	var r := Coplanar.analyze(s)
	var n: Array = r.normals
	var found := 0
	for j in s.prims.size():
		var pj: Dictionary = s.prims[j]
		if pj.type < 3 or pj.type > 10 or pj.materials[0] != 0:
			continue
		for i in s.prims.size():
			var pi: Dictionary = s.prims[i]
			if i == j or pi.type < 3 or pi.type > 10 or pi.materials[0] == 0:
				continue
			var dot: float = n[i].dot(n[j])
			if absf(dot) < 0.97:
				continue
			var vi: Vector3 = s.verts[pi.indices[0]]
			var dist := absf(n[j].dot(vi - s.verts[pj.indices[0]]))
			if dist > 3.0:
				continue
			# any vertex of i inside j's bounding box
			var lo := Vector3(1e9, 1e9, 1e9)
			var hi := -lo
			for idx in pj.indices:
				lo = lo.min(s.verts[idx])
				hi = hi.max(s.verts[idx])
			var inside := 0
			for idx in pi.indices:
				var v: Vector3 = s.verts[idx]
				if v.x >= lo.x - 0.5 and v.x <= hi.x + 0.5 and v.y >= lo.y - 0.5 and v.y <= hi.y + 0.5 and v.z >= lo.z - 0.5 and v.z <= hi.z + 0.5:
					inside += 1
			if inside > 0:
				found += 1
				if found < 25:
					print("black ", j, " fl=", pj.flags, " layer=", r.layers[j], "  vs ", i, " m=", pi.materials[0], " fl=", pi.flags, " layer=", r.layers[i], " dot=", snappedf(dot, 0.001), " dist=", snappedf(dist, 0.01))
	print("pairs ", found)
	quit()
