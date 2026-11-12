extends SceneTree


func _init() -> void:
	var dir := OS.get_environment("CARS_DIR")
	var s: StuntsShape = StuntsData.load_car_shape(dir, "MCMU")
	var d := StuntsData.load_dir(OS.get_environment("STUNTS_DIR"))
	var sm := ShapeMesh.new(d)
	print("verts ", s.verts.size(), " prims ", s.prims.size(), " scale ", s.h3d_scale)
	var lo := Vector3(1e9, 1e9, 1e9)
	var hi := -lo
	for v in s.verts:
		lo = lo.min(v)
		hi = hi.max(v)
	print("bounds ", lo, hi)
	var stats := {}
	for i in s.prims.size():
		var p: Dictionary = s.prims[i]
		var maxz := -1e9
		var minz := 1e9
		for idx in p.indices:
			maxz = maxf(maxz, s.verts[idx].z)
			minz = minf(minz, s.verts[idx].z)
		if minz < lo.z + 6.0 and p.type >= 3 and p.type <= 10:
			var key := "%s t%d fl%d" % [sm.material_color(p.materials[0]).to_html(false), p.type, p.flags]
			stats[key] = stats.get(key, 0) + 1
	for k in stats:
		print(k, " x", stats[k])
	quit()
