class_name BtoVm
extends RefCounted
## Interpreter for restunts' build_track_object (and subst_hillroad_track),
## translated from the original assembly by tools/gen_bto.py into BtoData.
## 16 bit registers, flat 64 KiB memory, the few runtime helpers (sin, cos,
## polar angles, 32 bit multiply and divide) implemented natively.

const END := 0xFFFF
const STACK_TOP := 0xFE00

# Opcode numbers, same order as BtoData.OPS.
const MOV := 0
const CMP := 1
const ADD := 2
const SUB := 3
const SHL := 4
const SAR := 5
const TEST := 6
const OR := 7
const XCHG := 8
const CALL := 9
const PUSH := 10
const POP := 11
const LES := 12
const IMUL := 13
const NEG := 14
const INC := 15
const DEC := 16
const CWD := 17
const CBW := 18
const JMP := 19
const JZ := 20
const JNZ := 21
const JL := 22
const JLE := 23
const JG := 24
const JGE := 25
const JB := 26
const JBE := 27
const JA := 28
const JNB := 29
const RETF := 30
const AND := 31
const SBB := 32
const ADC := 33
const XOR := 34
const SHR := 35

const SINTAB := [
	0, 101, 201, 302, 402, 503, 603, 704, 804, 904, 1005, 1105, 1205, 1306, 1406, 1506, 1606, 1706, 1806, 1906, 2006, 2105, 2205, 2305, 2404, 2503, 2603, 2702, 2801, 2900, 2999, 3098, 3196, 3295, 3393, 3492, 3590, 3688, 3786, 3883, 3981, 4078, 4176, 4273, 4370, 4467, 4563, 4660, 4756, 4852, 4948, 5044, 5139, 5235, 5330, 5425, 5520, 5614, 5708, 5803, 5897, 5990, 6084, 6177, 6270, 6363, 6455, 6547, 6639, 6731, 6823, 6914, 7005, 7096, 7186, 7276, 7366, 7456, 7545, 7635, 7723, 7812, 7900, 7988, 8076, 8163, 8250, 8337, 8423, 8509, 8595, 8680, 8765, 8850, 8935, 9019, 9102, 9186, 9269, 9352, 9434, 9516, 9598, 9679, 9760, 9841, 9921, 10001, 10080, 10159, 10238, 10316, 10394, 10471, 10549, 10625, 10702, 10778, 10853, 10928, 11003, 11077, 11151, 11224, 11297, 11370, 11442, 11514, 11585, 11656, 11727, 11797, 11866, 11935, 12004, 12072, 12140, 12207, 12274, 12340, 12406, 12472, 12537, 12601, 12665, 12729, 12792, 12854, 12916, 12978, 13039, 13100, 13160, 13219, 13279, 13337, 13395, 13453, 13510, 13567, 13623, 13678, 13733, 13788, 13842, 13896, 13949, 14001, 14053, 14104, 14155, 14206, 14256, 14305, 14354, 14402, 14449, 14497, 14543, 14589, 14635, 14680, 14724, 14768, 14811, 14854, 14896, 14937, 14978, 15019, 15059, 15098, 15137, 15175, 15213, 15250, 15286, 15322, 15357, 15392, 15426, 15460, 15493, 15525, 15557, 15588, 15619, 15649, 15679, 15707, 15736, 15763, 15791, 15817, 15843, 15868, 15893, 15917, 15941, 15964, 15986, 16008, 16029, 16049, 16069, 16088, 16107, 16125, 16143, 16160, 16176, 16192, 16207, 16221, 16235, 16248, 16261, 16273, 16284, 16295, 16305, 16315, 16324, 16332, 16340, 16347, 16353, 16359, 16364, 16369, 16373, 16376, 16379, 16381, 16383, 16384, 16384
]

var mem := PackedByteArray()
var regs: Array[int] = [0, 0, 0, 0, 0, 0, 0, 0]  # ax cx dx bx sp bp si di
var zf := false
var sf := false
var of := false
var cf := false
var pc := 0
var trace: Array[int] = []
var tracing := false


func _init() -> void:
	mem.resize(65536)
	for blob in BtoData.BLOBS:
		var bytes: Array = blob[1]
		for i in bytes.size():
			mem[blob[0] + i] = bytes[i]


## Fills the runtime tables the original builds at track load.
func load_track(items: PackedByteArray, terrain: PackedByteArray, walls: Array[Vector3i]) -> void:
	for i in items.size():
		mem[_sym("elemMapBlock") + i] = items[i]
	for i in terrain.size():
		mem[_sym("terrMapBlock") + i] = terrain[i]
	for i in walls.size():
		var a := _sym("wallDataBlock") + i * 6
		_w16(a, walls[i].x)
		_w16(a + 2, walls[i].y)
		_w16(a + 4, walls[i].z)
	_w16(_sym("td14_elem_map_main"), _sym("elemMapBlock"))
	_w16(_sym("td15_terr_map_main"), _sym("terrMapBlock"))
	_w16(_sym("wallptr"), _sym("wallDataBlock"))
	_w16(_sym("planptr"), 0xA000)
	for i in TrackObjects.TABLE.size():
		var o: Array = TrackObjects.TABLE[i]
		var a := _sym("trkObjectList") + i * 14
		_w16(a + 2, o[1])
		mem[a + 8] = o[2] & 0xFF
		mem[a + 9] = o[3] & 0xFF
		mem[a + 11] = o[4]
		mem[a + 12] = o[5] & 0xFF
	for k in 31:
		if k < 30:
			_w16(_sym("terraincenterpos") + k * 2, k * 1024 + 512)
			_w16(_sym("trackcenterpos2") + k * 2, k * 1024 + 512)
			_w16(_sym("trackcenterpos") + k * 2, k * 1024 + 512)
			_w16(_sym("trackrows") + k * 2, k * 30)
			_w16(_sym("terrainrows") + k * 2, k * 30)
		_w16(_sym("trackpos") + k * 2, k * 1024)
		_w16(_sym("trackpos2") + k * 2, k * 1024)
		_w16(_sym("terrainpos") + k * 2, k * 1024)


## Runs build_track_object for a wheel at `pos` that came from `prev`.
func build_track_object(pos: Vector3i, prev: Vector3i) -> void:
	var args := _sym("argScratch")
	for i in 3:
		_w16(args + i * 2, pos[i])
		_w16(args + 6 + i * 2, prev[i])
	_start("build_track_object", [args, args + 6])


func substitute_hill_road(terrain: int, element: int) -> int:
	_start("subst_hillroad_track", [terrain, element])
	return regs[0] & 0xFFFF


func get_var(name: String) -> int:
	return _r16s(_sym(name))


func get_byte(name: String) -> int:
	return mem[_sym(name)]


func set_var(name: String, value: int) -> void:
	_w16(_sym(name), value)


func _sym(name: String) -> int:
	return BtoData.SYMBOLS[name]


func _start(entry: String, args: Array) -> void:
	regs = [0, 0, 0, 0, 0, 0, 0, 0]
	regs[4] = STACK_TOP
	# cdecl: last argument pushed first.
	for i in range(args.size() - 1, -1, -1):
		_push(args[i])
	_push(0)  # cs
	_push(END)
	pc = BtoData.ENTRY[entry]
	_run()


func _run() -> void:
	var program: Array = BtoData.PROGRAM
	var guard := 0
	while pc != END:
		guard += 1
		if guard > 20000:
			push_error("build_track_object did not finish")
			return
		var ins: Array = program[pc]
		if tracing:
			trace.append(pc)
		pc += 1
		var op: int = ins[0]
		match op:
			MOV:
				_wr(ins[2], ins[1], _rd(ins[3], ins[1]))
			CMP:
				_sub_flags(_rd(ins[2], ins[1]), _rd(ins[3], ins[1]), ins[1])
			JMP:
				_jump(ins[2])
			JZ:
				if zf:
					pc = ins[2][1]
			JNZ:
				if not zf:
					pc = ins[2][1]
			JL:
				if sf != of:
					pc = ins[2][1]
			JLE:
				if zf or sf != of:
					pc = ins[2][1]
			JG:
				if not zf and sf == of:
					pc = ins[2][1]
			JGE:
				if sf == of:
					pc = ins[2][1]
			JB:
				if cf:
					pc = ins[2][1]
			JBE:
				if cf or zf:
					pc = ins[2][1]
			JA:
				if not cf and not zf:
					pc = ins[2][1]
			JNB:
				if not cf:
					pc = ins[2][1]
			ADD:
				var bits: int = ins[1]
				var a := _rd(ins[2], bits)
				var b := _rd(ins[3], bits)
				var r := a + b
				_add_flags(a, b, r, bits)
				_wr(ins[2], bits, r)
			SUB:
				var bits: int = ins[1]
				var a := _rd(ins[2], bits)
				var b := _rd(ins[3], bits)
				_sub_flags(a, b, bits)
				_wr(ins[2], bits, a - b)
			PUSH:
				_push(_rd(ins[2], 16))
			POP:
				_wr(ins[2], 16, _pop())
			CALL:
				_call(ins[2])
			RETF:
				pc = _pop()
				_pop()
			SHL, SAR, SHR:
				_shift(op, ins)
			NEG:
				var bits: int = ins[1]
				var a := _rd(ins[2], bits)
				var mask := (1 << bits) - 1
				var r := (-a) & mask
				cf = a & mask != 0
				of = (a & mask) == (1 << (bits - 1))
				_flags_zs(r, bits)
				_wr(ins[2], bits, r)
			INC, DEC:
				var bits: int = ins[1]
				var a := _rd(ins[2], bits)
				var d := 1 if op == INC else -1
				var r := a + d
				var keep := cf
				if op == INC:
					_add_flags(a, 1, r, bits)
				else:
					_sub_flags(a, 1, bits)
				cf = keep
				_wr(ins[2], bits, r)
			OR, AND, XOR, TEST:
				var bits: int = ins[1]
				var a := _rd(ins[2], bits)
				var b := _rd(ins[3], bits)
				var r := (a | b) if op == OR else ((a & b) if op != XOR else (a ^ b))
				cf = false
				of = false
				_flags_zs(r, bits)
				if op != TEST:
					_wr(ins[2], bits, r)
			CWD:
				regs[2] = 0xFFFF if regs[0] & 0x8000 else 0
			CBW:
				var low := regs[0] & 0xFF
				regs[0] = (low | 0xFF00) if low & 0x80 else low
			XCHG:
				var bits: int = ins[1]
				var a := _rd(ins[2], bits)
				var b := _rd(ins[3], bits)
				_wr(ins[2], bits, b)
				_wr(ins[3], bits, a)
			LES:
				var addr := _ea(ins[3])
				_wr(ins[2], 16, _r16(addr))
			IMUL:
				var a := _to_signed(regs[0], 16)
				var b := _to_signed(_rd(ins[2], ins[1]), 16)
				var r := a * b
				regs[0] = r & 0xFFFF
				regs[2] = (r >> 16) & 0xFFFF
				cf = r != _to_signed(r & 0xFFFF, 16)
				of = cf
			_:
				push_error("unsupported opcode %d" % op)
				return


func _jump(target: Array) -> void:
	if target[0] == 3:
		pc = target[1]
	else:  # table
		pc = BtoData.TABLES[target[1]][regs[3] >> 1]


func _call(target: Array) -> void:
	if target[0] == 3:
		_push(pc)
		pc = target[1]
		return
	match target[1]:
		"sin_fast":
			regs[0] = sin_fast(_r16(regs[4])) & 0xFFFF
		"cos_fast":
			regs[0] = sin_fast(_r16(regs[4]) + 0x100) & 0xFFFF
		"multiply_and_scale":
			var mul := _r16s(regs[4]) * _r16s(regs[4] + 2) * 4
			regs[0] = ((mul >> 16) + ((mul & 0x8000) >> 15)) & 0xFFFF
		"polarAngle":
			regs[0] = polar_angle(_r16s(regs[4]), _r16s(regs[4] + 2)) & 0xFFFF
		"polarRadius2D":
			regs[0] = polar_radius(_r16s(regs[4]), _r16s(regs[4] + 2)) & 0xFFFF
		"__aFlmul":
			var a := _r32s(regs[4])
			var b := _r32s(regs[4] + 4)
			var r := (a * b) & 0xFFFFFFFF
			regs[0] = r & 0xFFFF
			regs[2] = (r >> 16) & 0xFFFF
			regs[4] += 8
		"__aFldiv":
			var num := _r32s(regs[4])
			var den := _r32s(regs[4] + 4)
			var q := 0
			if den != 0:
				q = absi(num) / absi(den)
				if (num < 0) != (den < 0):
					q = -q
			q &= 0xFFFFFFFF
			regs[0] = q & 0xFFFF
			regs[2] = (q >> 16) & 0xFFFF
			regs[4] += 8
		_:
			push_error("unknown native " + str(target[1]))


static func sin_fast(angle: int) -> int:
	var s := angle & 0xFFFF
	var c := s & 0xFF
	match (s >> 8) & 3:
		0:
			return SINTAB[c]
		1:
			return SINTAB[0x100 - c]
		2:
			return -SINTAB[c]
	return -SINTAB[0x100 - c]


static func polar_angle(z: int, y: int) -> int:
	if z == 0 and y == 0:
		return 0
	return roundi(atan2(float(z), float(y)) * 1024.0 / TAU)


static func polar_radius(z: int, y: int) -> int:
	var r := absi(polar_angle(z, y))
	if r >= 0x100:
		r = -(r - 0x200)
	if r <= 0x80:
		return (absi(y) << 14) / sin_fast(r + 0x100)
	return (absi(z) << 14) / sin_fast(r)


# --- operands -----------------------------------------------------------------

func _ea(o: Array) -> int:
	var a: int = o[3]
	if o[1] >= 0:
		a += regs[o[1]]
	if o[2] >= 0:
		a += regs[o[2]]
	return a & 0xFFFF


func _rd(o: Array, bits: int) -> int:
	match o[0]:
		0:
			var r: int = o[1]
			if r < 8:
				return regs[r] & ((1 << bits) - 1) if bits == 8 else regs[r]
			if r < 12:
				return regs[r - 8] & 0xFF
			if r < 16:
				return (regs[r - 12] >> 8) & 0xFF
			return 0
		1:
			return o[1] & ((1 << bits) - 1)
	var a := _ea(o)
	return mem[a] if bits == 8 else _r16(a)


func _wr(o: Array, bits: int, value: int) -> void:
	match o[0]:
		0:
			var r: int = o[1]
			if r < 8:
				if bits == 8:
					regs[r] = (regs[r] & 0xFF00) | (value & 0xFF)
				else:
					regs[r] = value & 0xFFFF
			elif r < 12:
				regs[r - 8] = (regs[r - 8] & 0xFF00) | (value & 0xFF)
			elif r < 16:
				regs[r - 12] = (regs[r - 12] & 0x00FF) | ((value & 0xFF) << 8)
			return
	var a := _ea(o)
	if bits == 8:
		mem[a] = value & 0xFF
	else:
		_w16(a, value)


func _r16(a: int) -> int:
	a &= 0xFFFF
	return mem[a] | (mem[(a + 1) & 0xFFFF] << 8)


func _r16s(a: int) -> int:
	return _to_signed(_r16(a), 16)


func _r32s(a: int) -> int:
	return _to_signed(_r16(a) | (_r16(a + 2) << 16), 32)


func _w16(a: int, v: int) -> void:
	a &= 0xFFFF
	mem[a] = v & 0xFF
	mem[(a + 1) & 0xFFFF] = (v >> 8) & 0xFF


func _push(v: int) -> void:
	regs[4] = (regs[4] - 2) & 0xFFFF
	_w16(regs[4], v)


func _pop() -> int:
	var v := _r16(regs[4])
	regs[4] = (regs[4] + 2) & 0xFFFF
	return v


static func _to_signed(v: int, bits: int) -> int:
	v &= (1 << bits) - 1
	return v - (1 << bits) if v >= (1 << (bits - 1)) else v


# --- flags --------------------------------------------------------------------

func _flags_zs(r: int, bits: int) -> void:
	var mask := (1 << bits) - 1
	zf = r & mask == 0
	sf = r & (1 << (bits - 1)) != 0


func _sub_flags(a: int, b: int, bits: int) -> void:
	var mask := (1 << bits) - 1
	var sign := 1 << (bits - 1)
	a &= mask
	b &= mask
	var r := (a - b) & mask
	cf = a < b
	of = ((a ^ b) & (a ^ r) & sign) != 0
	_flags_zs(r, bits)


func _add_flags(a: int, b: int, r: int, bits: int) -> void:
	var mask := (1 << bits) - 1
	var sign := 1 << (bits - 1)
	a &= mask
	b &= mask
	cf = (a + b) > mask
	var rr := r & mask
	of = ((a ^ rr) & (b ^ rr) & sign) != 0
	_flags_zs(rr, bits)


func _shift(op: int, ins: Array) -> void:
	var bits: int = ins[1]
	var mask := (1 << bits) - 1
	var count: int = _rd(ins[3], 8) & 0x1F
	var a := _rd(ins[2], bits)
	if count == 0:
		return
	var r: int
	if op == SHL:
		r = (a << count) & mask
		cf = ((a << (count - 1)) & (1 << (bits - 1))) != 0
	elif op == SAR:
		r = (_to_signed(a, bits) >> count) & mask
		cf = ((_to_signed(a, bits) >> (count - 1)) & 1) != 0
	else:
		r = (a & mask) >> count
		cf = ((a >> (count - 1)) & 1) != 0
	_flags_zs(r, bits)
	_wr(ins[2], bits, r)
