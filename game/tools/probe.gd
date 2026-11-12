extends SceneTree


func _init() -> void:
	var s: StuntsShape = StuntsData.load_car_shape(OS.get_environment("STUNTS_DIR"), OS.get_environment("CAR"))
	for i in s.prims.size():
		var p: Dictionary = s.prims[i]
		if p.type == 12:
			var pts := []
			for idx in p.indices:
				pts.append(s.verts[idx])
			print("wheel prim ", i, " idx ", Array(p.indices), " ", pts)
	print("verts ", s.verts.size())
	for k in range(8, mini(32, s.verts.size())):
		print(k, " ", s.verts[k])
	quit()
