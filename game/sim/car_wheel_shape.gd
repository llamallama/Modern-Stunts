class_name CarWheelShape
extends RefCounted
## The player car's animated wheels: the wheel setup of shape3d_load_car_shapes and
## sub_204AE, ported from the original assembly (asmorig/seg004.asm). They rewrite
## the car shape's own wheel vertices, as the original does. The C version in
## restunts differs from the assembly in two places, and the assembly is followed:
## steering is redone when the angle changed, and suspension travel keeps its sign.

## Vertices 8 to 31 of a car shape are its four wheels, six vertices each.
const FIRST_VERT := 8
const WHEELS := 4
const VERTS_PER_WHEEL := 6
const FRONT_VERTS := 12
const TOTAL_VERTS := WHEELS * VERTS_PER_WHEEL

var _shape: StuntsShape  # the classic (3SH) shape steering and suspension move
var _target: StuntsShape = null  # the H3D shape drawn instead, given the same wheels scaled
var _pivots: Array[Vector3i] = []  # carshapevec, carshapevec2
var _base: Array[Vector3i] = []  # carshapevecs to carshapevecs4
## word_443E8: the drawn travel of each wheel, then the drawn steering angle.
var _shown: Array[int] = [0, 0, 0, 0, 0]


func _init(shape: StuntsShape) -> void:
	if shape.classic != null:
		_target = shape
		shape = shape.classic
	_shape = shape
	var v: Array[Vector3i] = []
	for i in TOTAL_VERTS:
		v.append(Vector3i(shape.verts[FIRST_VERT + i]))
	_pivots.append(Vector3i((v[3].x + v[0].x) >> 1, 0, v[0].z))
	_pivots.append(Vector3i((v[6].x + v[9].x) >> 1, 0, v[6].z))
	for i in TOTAL_VERTS:
		if i < FRONT_VERTS:
			var pivot := _pivots[0 if i < VERTS_PER_WHEEL else 1]
			_base.append(Vector3i(pivot.x - v[i].x, v[i].y, pivot.z - v[i].z))
		else:
			_base.append(v[i])


## sub_204AE: applies the steering angle and suspension travel. Returns whether
## any vertex changed.
func update(steering: int, travel: Array[int]) -> bool:
	var changed := false
	if _shown[WHEELS] != steering:
		var s := BtoVm.sin_fast(steering >> 1)
		var c := BtoVm.sin_fast((steering >> 1) + 0x100)
		for i in FRONT_VERTS:
			var pivot := _pivots[0 if i < VERTS_PER_WHEEL else 1]
			var b := _base[i]
			var old := _shape.verts[FIRST_VERT + i]
			_shape.verts[FIRST_VERT + i] = Vector3(
				pivot.x + BtoVm.multiply_and_scale(b.z, s) + BtoVm.multiply_and_scale(b.x, c),
				old.y,
				pivot.z + BtoVm.multiply_and_scale(b.x, s) + BtoVm.multiply_and_scale(b.z, c))
		_shown[WHEELS] = steering
		changed = true
	for j in WHEELS:
		var size := absi(travel[j]) >> 6
		var drawn := -size if travel[j] < 0 else size
		if _shown[j] == drawn:
			continue
		for i in range(j * VERTS_PER_WHEEL, (j + 1) * VERTS_PER_WHEEL):
			var old := _shape.verts[FIRST_VERT + i]
			_shape.verts[FIRST_VERT + i] = Vector3(old.x, _base[i].y - drawn, old.z)
		_shown[j] = drawn
		changed = true
	if changed and _target != null:
		_target.sync_wheels_from_classic()
	return changed
