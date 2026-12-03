class_name Mat14
extends RefCounted
## 3x3 matrices in 14 bit fixed point, order _11 _21 _31 _12 ..., angles /1024;
## ports mat_rot_x/y/z (seg024), mat_multiply/mat_mul_vector (seg012).

const ONE := 0x4000
static var _identity := PackedInt32Array([ONE, 0, 0, 0, ONE, 0, 0, 0, ONE])


static func identity() -> PackedInt32Array:
	return _identity


static func rot_x(angle: int) -> PackedInt32Array:
	var c := BtoVm.cos_fast(angle)
	var s := BtoVm.sin_fast(angle)
	return PackedInt32Array([ONE, 0, 0, 0, c, s, 0, -s, c])


static func rot_y(angle: int) -> PackedInt32Array:
	var c := BtoVm.cos_fast(angle)
	var s := BtoVm.sin_fast(angle)
	return PackedInt32Array([c, 0, -s, 0, ONE, 0, s, 0, c])


static func rot_z(angle: int) -> PackedInt32Array:
	var c := BtoVm.cos_fast(angle)
	var s := BtoVm.sin_fast(angle)
	return PackedInt32Array([c, s, 0, -s, c, 0, 0, 0, ONE])


## mat_multiply(right, left): left times right, each product floored (a >> 14).
static func multiply(left: PackedInt32Array, right: PackedInt32Array) -> PackedInt32Array:
	var out := PackedInt32Array()
	out.resize(9)
	for col in 3:
		var r0 := right[col * 3]
		var r1 := right[col * 3 + 1]
		var r2 := right[col * 3 + 2]
		for row in 3:
			out[col * 3 + row] = ((left[row] * r0) >> 14) + ((left[3 + row] * r1) >> 14) + ((left[6 + row] * r2) >> 14)
	return out


## mat_rot_zxy (seg006): flag 0 is Y*(X*Z), 1 is Z*(X*Y), whole turns left out;
## products are floored, so the grouping matters to the last bit.
static func rot_zxy(z: int, x: int, y: int, flag := 0) -> PackedInt32Array:
	var has_z := z & 0x3FF != 0
	var has_x := x & 0x3FF != 0
	var has_y := y & 0x3FF != 0
	var mz := rot_z(z) if has_z else _identity
	var mx := rot_x(x) if has_x else _identity
	var my := rot_y(y & 0x3FF) if has_y else _identity
	var order1 := (flag & 1) != 0
	if has_z and has_x and has_y:
		return multiply(mz, multiply(mx, my)) if order1 else multiply(my, multiply(mx, mz))
	if has_x and has_y:
		return multiply(mx, my) if order1 else multiply(my, mx)
	if has_z and has_y:
		return multiply(mz, my) if order1 else multiply(my, mz)
	if has_z and has_x:
		return multiply(mz, mx) if order1 else multiply(mx, mz)
	if has_z:
		return mz
	if has_x:
		return mx
	return my


## AX after mat_mul_vector: the last imul word shifted twice, else _33.
static func mul_vector_ax(v: Vector3i, m: PackedInt32Array) -> int:
	if m[8] == 0 or v.z == 0:
		return m[8] & 0xFFFF
	return (m[8] * v.z << 2) & 0xFFFF


## mat_mul_vector: out.x = _11 x + _12 y + _13 z, each product floored.
static func mul_vector(v: Vector3i, m: PackedInt32Array) -> Vector3i:
	return Vector3i(
		((m[0] * v.x) >> 14) + ((m[3] * v.y) >> 14) + ((m[6] * v.z) >> 14),
		((m[1] * v.x) >> 14) + ((m[4] * v.y) >> 14) + ((m[7] * v.z) >> 14),
		((m[2] * v.x) >> 14) + ((m[5] * v.y) >> 14) + ((m[8] * v.z) >> 14))


## mat_invert (seg012.asm): the transpose, a rotation's inverse.
static func transpose(m: PackedInt32Array) -> PackedInt32Array:
	return PackedInt32Array([m[0], m[3], m[6], m[1], m[4], m[7], m[2], m[5], m[8]])
