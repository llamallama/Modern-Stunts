extends SceneTree


func _init() -> void:
	var dir := ProjectSettings.globalize_path("res://../reference/restunts/stunts/")
	var d := StuntsData.load_dir(dir)
	for name in ["rdup"]:
		var s: StuntsShape = d.shapes[name]
		var r := Coplanar.analyze(s)
		print("== ", name, " pairs=", r.pairs)
		for i in s.prims.size():
			var p: Dictionary = s.prims[i]
			if p.type < 3 or p.type > 10:
				continue
			var n: Vector3 = r.normals[i]
			var pts := []
			for idx in p.indices:
				pts.append(s.verts[idx])
			print("  prim ", i, " flags=", p.flags, " mat=", p.materials[0], " layer=", r.layers[i], " normal=", n, " verts=", pts)
	quit()
