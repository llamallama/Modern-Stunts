class_name Mat14
extends RefCounted
## The original's 3x3 matrices in 14 bit fixed point (0x4000 = 1), ported from
## asmorig: mat_rot_x/y/z (seg024), mat_multiply and mat_mul_vector (seg012) and
## mat_rot_zxy (seg006). A matrix is 9 words in the original's memory order
## _11 _21 _31 _12 _22 _32 _13 _23 _33 (first digit the row); every product is
## floored (>> 14) before it is added, as the asm does. Angles in 1/1024 turns.

const ONE := 0x4000


static func identity() -> PackedInt32Array:
	return PackedInt32Array([ONE, 0, 0, 0, ONE, 0, 0, 0, ONE])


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


static func _term(a: int, b: int) -> int:
	if a == 0 or b == 0:
		return 0
	return (a * b) >> 14


## mat_multiply(right, left): left times right.
static func multiply(left: PackedInt32Array, right: PackedInt32Array) -> PackedInt32Array:
	var out := PackedInt32Array()
	out.resize(9)
	for col in 3:
		for row in 3:
			var sum := 0
			for k in 3:
				sum += _term(left[k * 3 + row], right[col * 3 + k])
			out[col * 3 + row] = sum
	return out


## mat_rot_zxy(z, x, y, flag) of seg006.asm: flag 0 is Y*X*Z (Z applied first), flag 1 is Z*X*Y; an
## angle that is a whole turn is left out. With all three angles the original multiplies the inner pair
## first, Y * (X * Z) and Z * (X * Y); every product is floored, so the grouping changes the last bit.
static func rot_zxy(z: int, x: int, y: int, flag := 0) -> PackedInt32Array:
	var has_z := z & 0x3FF != 0
	var has_x := x & 0x3FF != 0
	var has_y := y & 0x3FF != 0
	var mz := rot_z(z) if has_z else identity()
	var mx := rot_x(x) if has_x else identity()
	var my := rot_y(y & 0x3FF) if has_y else identity()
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


## mat_mul_vector: out.x = _11 x + _12 y + _13 z, each product floored.
static func mul_vector(v: Vector3i, m: PackedInt32Array) -> Vector3i:
	return Vector3i(
		_term(m[0], v.x) + _term(m[3], v.y) + _term(m[6], v.z),
		_term(m[1], v.x) + _term(m[4], v.y) + _term(m[7], v.z),
		_term(m[2], v.x) + _term(m[5], v.y) + _term(m[8], v.z))


## mat_invert (seg012.asm): the transpose, a rotation's inverse.
static func transpose(m: PackedInt32Array) -> PackedInt32Array:
	return PackedInt32Array([m[0], m[3], m[6], m[1], m[4], m[7], m[2], m[5], m[8]])
