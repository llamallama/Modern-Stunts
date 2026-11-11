extends SceneTree
## Checks Mat14 (fixed point, from the asm) against the float matrices the physics uses,
## and mode 2's offset for a level car heading north: (-54, 99, -177) worked out by hand.

func _init() -> void:
	var worst := 0.0
	var inverse_worst := 0
	var rng := RandomNumberGenerator.new()
	rng.seed = 7
	for i in 400:
		var z := rng.randi_range(-60, 60)
		var x := rng.randi_range(-120, 120)
		var y := rng.randi_range(0, 1023)
		var fixed := Mat14.rot_zxy(-z, -x, y, 0)
		var basis := CarWheels._rot_zxy(-z, -x, y)
		var v := Vector3i(rng.randi_range(-3000, 3000), rng.randi_range(-3000, 3000), rng.randi_range(-3000, 3000))
		var a := Mat14.mul_vector(v, fixed)
		var b := basis * Vector3(v)
		worst = maxf(worst, (Vector3(a) - b).length())
		var back := Mat14.mul_vector(a, Mat14.rot_zxy(z, x, -y, 1))
		inverse_worst = maxi(inverse_worst, int((Vector3(back) - Vector3(v)).length()))
	print("max difference to the float matrices: %.2f units on vectors of up to 5000; inverse round trip: %d" % [worst, inverse_worst])
	var offset := Mat14.mul_vector(Vector3i(0, 0, CameraRig.DISTANCE), Mat14.rot_zxy(0, -CameraRig.ELEVATION, 0 - CameraRig.AZIMUTH))
	print("mode 2 offset for a car heading north: ", offset, " (by hand -54, 99, -177)")
	quit(0 if worst < 6.0 and inverse_worst <= 8 else 1)
