class_name CarStateBridge
extends RefCounted
## Writes groups of the port car's fields into a CARSTATE of the translated
## routines' data segment, for the diff tools; base is the CARSTATE's address.


static func _at(base: int, field: String, offset := 0) -> int:
	return base + int(BtoData.STRUCTS["CARSTATE"][field]) + offset


static func _word(vm: BtoVm, at: int, value: int) -> void:
	vm.poke(at, value)
	vm.poke(at + 1, value >> 8)


static func _dword(vm: BtoVm, at: int, value: int) -> void:
	_word(vm, at, value)
	_word(vm, at + 2, value >> 16)


## Position (three dwords) and rotation (three words).
static func write_pose(vm: BtoVm, base: int, pos: Vector3i, rot: Vector3i) -> void:
	for i in 3:
		_dword(vm, _at(base, "car_posWorld1", i * 4), pos[i])
		_word(vm, _at(base, "car_rotate", i * 2), rot[i])


## Where the track guide stands: the path point, direction, field B6 and the
## path index.
static func write_guide(vm: BtoVm, base: int, point: Vector3i, direction: int, b6: int, path_index: int) -> void:
	for k in 3:
		_word(vm, _at(base, "car_vec_unk3", k * 2), point[k])
	_word(vm, _at(base, "field_48"), direction)
	_word(vm, _at(base, "field_B6"), b6)
	_word(vm, _at(base, "car_trackdata3_index"), path_index)


## The four wheels' rc1, rc2, rc4, rc5 (rc3 is zero), world coordinates and
## surfaces, and the surface sums; the sum of all wheels is zero in the air.
static func write_wheels(vm: BtoVm, base: int, p: Dictionary) -> void:
	var front := 0
	var rear := 0
	for i in 4:
		_word(vm, _at(base, "car_rc1", i * 2), p.rc1[i])
		_word(vm, _at(base, "car_rc2", i * 2), p.rc2[i])
		_word(vm, _at(base, "car_rc3", i * 2), 0)
		_word(vm, _at(base, "car_rc4", i * 2), p.rc4[i])
		_word(vm, _at(base, "car_rc5", i * 2), p.rc5[i])
		for k in 3:
			_word(vm, _at(base, "car_whlWorldCrds1", i * 6 + k * 2), int(p.whl1[i][k]))
			_word(vm, _at(base, "car_whlWorldCrds2", i * 6 + k * 2), int(p.whl2[i][k]))
		vm.poke(_at(base, "car_surfaceWhl", i), p.surf[i])
		if i < 2:
			front += p.surf[i]
		else:
			rear += p.surf[i]
	vm.poke(_at(base, "car_sumSurfFrontWheels"), front)
	vm.poke(_at(base, "car_sumSurfRearWheels"), rear)
	vm.poke(_at(base, "car_sumSurfAllWheels"), (front + rear) if p.on_ground else 0)
