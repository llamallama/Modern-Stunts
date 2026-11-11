extends SceneTree
## Checks the sign conventions that turn a Godot camera into the original's (heading, pitch, roll):
## the original's camera matrix Rz(roll) Rx(pitch) Ry(heading) must give the same camera-frame
## vectors as the Godot camera. Prints the sign choice that works, and the sky plans for a few cases.

func _ry(v: Vector3, a: int) -> Vector3:
	var c := cos(a * TAU / 1024.0)
	var s := sin(a * TAU / 1024.0)
	return Vector3(c * v.x + s * v.z, v.y, -s * v.x + c * v.z)


func _init() -> void:
	var rng := RandomNumberGenerator.new()
	rng.seed = 7
	for signs in [[1, 1, 1], [1, 1, -1], [1, -1, 1], [1, -1, -1], [-1, 1, 1], [-1, 1, -1], [-1, -1, 1], [-1, -1, -1]]:
		var worst := 0.0
		for n in 50:
			var yaw := rng.randf_range(-3.0, 3.0)
			var pitch := rng.randf_range(-1.0, 1.0)
			var roll := rng.randf_range(-1.0, 1.0)
			var basis := Basis.from_euler(Vector3(pitch, yaw, roll), EULER_ORDER_YXZ)
			var e := basis.get_euler(EULER_ORDER_YXZ)  # x pitch, y yaw, z roll
			var w := Vector3(rng.randf_range(-5, 5), rng.randf_range(-5, 5), rng.randf_range(-5, 5))
			var cam_g := basis.inverse() * w
			var expected := Vector3(cam_g.x, cam_g.y, -cam_g.z)  # original camera frame: +z forward
			var wo := Vector3(w.x, w.y, -w.z)
			var u := 1024.0 / TAU
			var h := roundi(signs[0] * e.y * u)
			var p := roundi(signs[1] * e.x * u)
			var r := roundi(signs[2] * e.z * u)
			var got := Horizon._rz(Horizon._rx(_ry(wo, h), p), r)
			worst = maxf(worst, (got - expected).length())
		print("signs heading/pitch/roll ", signs, " worst error ", worst)
	quit()
