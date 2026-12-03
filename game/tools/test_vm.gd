extends HeadlessTool
## BtoVm's instructions, jumps and native maths against 8086 rules and the asm
## (seg006/010/012/024), and a scan for jumps on flags the VM does not model.

const MATRIX_A := 0xE000
const MATRIX_B := 0xE020
const MATRIX_OUT := 0xE040
const VEC_IN := 0xE060
const VEC_OUT := 0xE070
## _track_routines' tracks. DEFAULT.TRK comes last because the other routines
## run on it after track_setup.
const TRACKS := ["ACHTER.TRK", "B2.TRK", "BURP.TRK", "DARE.TRK", "DEFAULT.TRK"]

var _vm := BtoVm.new()
var _fail := 0
var _checks := 0


func _init() -> void:
	if OS.get_environment("VM") == "native":
		var shim := NativeShim.new()
		_vm = shim
		_opcode_numbers()
		_instructions()
		_jumps()
		_native_helpers(shim.native)
		_track_routines()
		_expect("native set_program of the shim's runs", shim.refused, "")
	else:
		_opcode_numbers()
		_instructions()
		_jumps()
		_helpers()
		_scan()
	print("%d checks, %d failed" % [_checks, _fail])
	finish(0 if _fail == 0 else 1)


func _expect(what: String, got, want) -> void:
	_checks += 1
	if got != want:
		_fail += 1
		if _fail <= 40:
			print("FAIL %s: got %s want %s" % [what, str(got), str(want)])


## Runs one instruction; its operands are ax (0) and cx (1) unless `ins` says
## otherwise.
func _exec(ins: Array, ax: int, cx: int, carry := false, dx := 0) -> void:
	_vm.program = [ins, [BtoVm.JMP, 16, [3, BtoVm.END], null]]
	_vm.regs = [ax, cx, dx, 0, BtoVm.STACK_TOP, 0, 0, 0]
	_vm.cf = carry
	_vm.zf = false
	_vm.sf = false
	_vm.of = false
	_vm.es = 0
	_vm.ds = 0
	_vm.pc = 0
	_vm._run()
	_vm.program = BtoData.PROGRAM


## Every BtoVm opcode constant equals its name's index in BtoData.OPS.
func _opcode_numbers() -> void:
	var consts: Dictionary = (BtoVm as Script).get_script_constant_map()
	for i in BtoData.OPS.size():
		_expect("opcode " + BtoData.OPS[i], consts.get(BtoData.OPS[i].to_upper(), -1), i)


func _flags() -> String:
	return "c%d z%d s%d o%d" % [int(_vm.cf), int(_vm.zf), int(_vm.sf), int(_vm.of)]


func _instructions() -> void:
	var ax := [0, 0]
	var cx := [0, 1]
	var al := [0, 8]
	var cl := [0, 9]
	# [name, instruction, ax, cx, carry in, ax out, flags out or "" to skip]
	var cases := [
		["add 7FFF+1", [BtoVm.ADD, 16, ax, cx], 0x7FFF, 1, false, 0x8000, "c0 z0 s1 o1"],
		["add FFFF+1", [BtoVm.ADD, 16, ax, cx], 0xFFFF, 1, false, 0, "c1 z1 s0 o0"],
		["add 8000+8000", [BtoVm.ADD, 16, ax, cx], 0x8000, 0x8000, false, 0, "c1 z1 s0 o1"],
		["add al 7F+1", [BtoVm.ADD, 8, al, cl], 0x127F, 1, false, 0x1280, "c0 z0 s1 o1"],
		["sub 0-1", [BtoVm.SUB, 16, ax, cx], 0, 1, false, 0xFFFF, "c1 z0 s1 o0"],
		["sub 8000-1", [BtoVm.SUB, 16, ax, cx], 0x8000, 1, false, 0x7FFF, "c0 z0 s0 o1"],
		["sub 5-5", [BtoVm.SUB, 16, ax, cx], 5, 5, false, 0, "c0 z1 s0 o0"],
		["cmp 3-5 keeps ax", [BtoVm.CMP, 16, ax, cx], 3, 5, false, 3, "c1 z0 s1 o0"],
		["cmp 7FFF-FFFF", [BtoVm.CMP, 16, ax, cx], 0x7FFF, 0xFFFF, false, 0x7FFF, "c1 z0 s1 o1"],
		["adc FFFF+0+c", [BtoVm.ADC, 16, ax, cx], 0xFFFF, 0, true, 0, "c1 z1 s0 o0"],
		["adc 7FFF+0+c", [BtoVm.ADC, 16, ax, cx], 0x7FFF, 0, true, 0x8000, "c0 z0 s1 o1"],
		["sbb 0-0-c", [BtoVm.SBB, 16, ax, cx], 0, 0, true, 0xFFFF, "c1 z0 s1 o0"],
		["sbb 8000-0-c", [BtoVm.SBB, 16, ax, cx], 0x8000, 0, true, 0x7FFF, "c0 z0 s0 o1"],
		["inc FFFF keeps carry set", [BtoVm.INC, 16, ax, null], 0xFFFF, 0, true, 0, "c1 z1 s0 o0"],
		["inc 7FFF keeps carry clear", [BtoVm.INC, 16, ax, null], 0x7FFF, 0, false, 0x8000, "c0 z0 s1 o1"],
		["dec 0 keeps carry clear", [BtoVm.DEC, 16, ax, null], 0, 0, false, 0xFFFF, "c0 z0 s1 o0"],
		["dec 8000 keeps carry set", [BtoVm.DEC, 16, ax, null], 0x8000, 0, true, 0x7FFF, "c1 z0 s0 o1"],
		["neg 1", [BtoVm.NEG, 16, ax, null], 1, 0, false, 0xFFFF, "c1 z0 s1 o0"],
		["neg 0", [BtoVm.NEG, 16, ax, null], 0, 0, true, 0, "c0 z1 s0 o0"],
		["neg 8000", [BtoVm.NEG, 16, ax, null], 0x8000, 0, false, 0x8000, "c1 z0 s1 o1"],
		["and", [BtoVm.AND, 16, ax, cx], 0xF0F0, 0x8F00, true, 0x8000, "c0 z0 s1 o0"],
		["or", [BtoVm.OR, 16, ax, cx], 0, 0, true, 0, "c0 z1 s0 o0"],
		["xor", [BtoVm.XOR, 16, ax, cx], 0xFFFF, 0x7FFF, true, 0x8000, "c0 z0 s1 o0"],
		["test keeps ax", [BtoVm.TEST, 16, ax, cx], 0x00FF, 0xFF00, true, 0x00FF, "c0 z1 s0 o0"],
		["shl 8001,1", [BtoVm.SHL, 16, ax, [1, 1]], 0x8001, 0, false, 0x0002, ""],
		["shl 1234,cl=4", [BtoVm.SHL, 16, ax, cl], 0x1234, 4, false, 0x2340, ""],
		["shr 8001,1", [BtoVm.SHR, 16, ax, [1, 1]], 0x8001, 0, false, 0x4000, ""],
		["sar 8001,1", [BtoVm.SAR, 16, ax, [1, 1]], 0x8001, 0, false, 0xC000, ""],
		["sar FFF0,cl=4", [BtoVm.SAR, 16, ax, cl], 0xFFF0, 4, false, 0xFFFF, ""],
		["sar 7FF0,cl=6", [BtoVm.SAR, 16, ax, cl], 0x7FF0, 6, false, 0x01FF, ""],
		["rcr 0001 c0", [BtoVm.RCR, 16, ax, [1, 1]], 0x0001, 0, false, 0x0000, ""],
		["rcr 0002 c1", [BtoVm.RCR, 16, ax, [1, 1]], 0x0002, 0, true, 0x8001, ""],
		["rcl 8000 c0", [BtoVm.RCL, 16, ax, [1, 1]], 0x8000, 0, false, 0x0000, ""],
		["rcl 0001 c1", [BtoVm.RCL, 16, ax, [1, 1]], 0x0001, 0, true, 0x0003, ""],
		["rol al 81 keeps ah", [BtoVm.ROL, 8, al, [1, 1]], 0x1281, 0, false, 0x1203, ""],
		["rol 4000 c1", [BtoVm.ROL, 16, ax, [1, 1]], 0x4000, 0, true, 0x8000, ""],
		["cbw 80", [BtoVm.CBW, 16, null, null], 0x1280, 0, false, 0xFF80, ""],
		["cbw 7F", [BtoVm.CBW, 16, null, null], 0x127F, 0, false, 0x007F, ""],
		["not 16", [BtoVm.NOT, 16, ax, null], 0x00FF, 0, false, 0xFF00, ""],
		["not al keeps ah", [BtoVm.NOT, 8, al, null], 0x12F0, 0, false, 0x120F, ""],
		["adc al FF+0+c", [BtoVm.ADC, 8, al, cl], 0x12FF, 0, true, 0x1200, "c1 z1 s0 o0"],
		["adc al 7F+0+c", [BtoVm.ADC, 8, al, cl], 0x127F, 0, true, 0x1280, "c0 z0 s1 o1"],
		["sbb al 0-0-c", [BtoVm.SBB, 8, al, cl], 0x1200, 0, true, 0x12FF, "c1 z0 s1 o0"],
		["sbb al 80-0-c", [BtoVm.SBB, 8, al, cl], 0x1280, 0, true, 0x127F, "c0 z0 s0 o1"],
		["stc", [BtoVm.STC, 16, null, null], 0x1234, 0, false, 0x1234, "c1 z0 s0 o0"],
		["clc", [BtoVm.CLC, 16, null, null], 0x1234, 0, true, 0x1234, "c0 z0 s0 o0"],
		["mov", [BtoVm.MOV, 16, ax, cx], 1, 0xBEEF, false, 0xBEEF, ""],
		["mov al keeps ah", [BtoVm.MOV, 8, al, cl], 0x1200, 0x34, false, 0x1234, ""],
	]
	for c in cases:
		_exec(c[1], c[2], c[3], c[4])
		_expect(c[0], _vm.regs[0], c[5])
		if c[6] != "":
			_expect(c[0] + " flags", _flags(), c[6])
	# carries out of shifts and rotates
	for c in [["shl 8001,1", BtoVm.SHL, 0x8001, 1, false, true], ["shl 1234,4", BtoVm.SHL, 0x1234, 4, false, true], ["shr 8001,1", BtoVm.SHR, 0x8001, 1, false, true],
			["sar 8001,1", BtoVm.SAR, 0x8001, 1, false, true], ["sar FFF0,4", BtoVm.SAR, 0xFFF0, 4, true, false], ["rcr 0001", BtoVm.RCR, 1, 1, false, true],
			["rcr 0002 c1", BtoVm.RCR, 2, 1, true, false], ["rcl 8000", BtoVm.RCL, 0x8000, 1, false, true], ["rcl 0001 c1", BtoVm.RCL, 1, 1, true, false],
			["rol 8000", BtoVm.ROL, 0x8000, 1, false, true], ["rol 4000 c1", BtoVm.ROL, 0x4000, 1, true, false]]:
		_exec([c[1], 16, ax, [1, c[3]]], c[2], 0, c[4])
		_expect(c[0] + " carry", _vm.cf, c[5])
	# multiply and divide: [name, op, ax, cx, dx in, ax out, dx out]
	for c in [["imul -1*2", BtoVm.IMUL, 0xFFFF, 2, 0, 0xFFFE, 0xFFFF], ["imul 4000*4", BtoVm.IMUL, 0x4000, 4, 0, 0, 1], ["imul -300*-300", BtoVm.IMUL, 0xFED4, 0xFED4, 0, 0x5F90, 1],
			["mul FFFF*2", BtoVm.MUL, 0xFFFF, 2, 0, 0xFFFE, 1], ["mul 1234*10", BtoVm.MUL, 0x1234, 0x10, 0, 0x2340, 1],
			["idiv -7/2", BtoVm.IDIV, 0xFFF9, 2, 0xFFFF, 0xFFFD, 0xFFFF], ["idiv 7/-2", BtoVm.IDIV, 7, 0xFFFE, 0, 0xFFFD, 1], ["idiv 100000/7", BtoVm.IDIV, 0x86A0, 7, 1, 14285, 5],
			["div 10000h/2", BtoVm.DIV, 0, 2, 1, 0x8000, 0], ["div FFFFh/10h", BtoVm.DIV, 0xFFFF, 0x10, 0, 0x0FFF, 0xF]]:
		_exec([c[1], 16, cx, null], c[2], c[3], false, c[4])
		_expect(c[0] + " ax", _vm.regs[0], c[5])
		_expect(c[0] + " dx", _vm.regs[2], c[6])
	# 8-bit: [name, op, ax, cl in, ax out, carry and overflow out or null]
	for c in [["mul al 5*6", BtoVm.MUL, 0x1205, 6, 0x001E, false], ["mul al FF*2", BtoVm.MUL, 0x12FF, 2, 0x01FE, true],
			["mul al 10*10", BtoVm.MUL, 0x0010, 0x10, 0x0100, true],
			["div ax/10h", BtoVm.DIV, 0x0107, 0x10, 0x0710, null], ["div ax/2", BtoVm.DIV, 0x00FF, 2, 0x017F, null]]:
		_exec([c[1], 8, cl, null], c[2], c[3])
		_expect(c[0] + " ax", _vm.regs[0], c[4])
		if c[5] != null:
			_expect(c[0] + " carry", [_vm.cf, _vm.of], [c[5], c[5]])
	_exec([BtoVm.IMUL, 16, cx, null], 0x4000, 4)
	_expect("imul overflow carry", _vm.cf, true)
	_exec([BtoVm.IMUL, 16, cx, null], 0xFFFF, 2)
	_expect("imul no overflow carry", _vm.cf, false)
	_exec([BtoVm.CWD, 16, null, null], 0x8000, 0)
	_expect("cwd negative", _vm.regs[2], 0xFFFF)
	_exec([BtoVm.CWD, 16, null, null], 0x7FFF, 0, false, 0xFFFF)
	_expect("cwd positive", _vm.regs[2], 0)
	_exec([BtoVm.XCHG, 16, ax, cx], 0x1111, 0x2222)
	_expect("xchg", [_vm.regs[0], _vm.regs[1]], [0x2222, 0x1111])
	# memory: mov to [bx+si+5], lea, les, push/pop, movsw, rep movsw, loop
	_vm._w16(0xE100, 0xABCD)
	_vm._w16(0xE102, 0x1000)
	_vm.program = [[BtoVm.LES, 16, [0, 3], [2, -1, -1, 0xE100, 0]], [BtoVm.LEA, 16, ax, [2, 3, 7, 5, 0]], [BtoVm.JMP, 16, [3, BtoVm.END], null]]
	_vm.regs = [0, 0, 0, 0, BtoVm.STACK_TOP, 0, 0, 0x0100]
	_vm.pc = 0
	_vm._run()
	_expect("les bx", _vm.regs[3], 0xABCD)
	_expect("les es", _vm.es, 0x1000)
	_expect("lea bx+di+5", _vm.regs[0], (0xABCD + 0x0100 + 5) & 0xFFFF)
	_vm.es = 0
	_vm.program = [[BtoVm.LDS, 16, [0, 3], [2, -1, -1, 0xE100, 0]], [BtoVm.JMP, 16, [3, BtoVm.END], null]]
	_vm.regs = [0, 0, 0, 0, BtoVm.STACK_TOP, 0, 0, 0]
	_vm.pc = 0
	_vm._run()
	_expect("lds bx", _vm.regs[3], 0xABCD)
	_expect("lds ds", _vm.ds, 0x1000)
	_vm.ds = 0
	_vm.program = [[BtoVm.PUSH, 16, ax, null], [BtoVm.PUSH, 16, cx, null], [BtoVm.POP, 16, ax, null], [BtoVm.POP, 16, cx, null], [BtoVm.JMP, 16, [3, BtoVm.END], null]]
	_vm.regs = [0x1111, 0x2222, 0, 0, BtoVm.STACK_TOP, 0, 0, 0]
	_vm.pc = 0
	_vm._run()
	_expect("push/pop order", [_vm.regs[0], _vm.regs[1], _vm.regs[4]], [0x2222, 0x1111, BtoVm.STACK_TOP])
	for i in 4:
		_vm._w16(0xE200 + i * 2, 0x1000 + i)
		_vm._w16(0xE300 + i * 2, 0)
	_vm.program = [[BtoVm.MOVSW, 16, null, null], [BtoVm.REPMOVSW, 16, null, null], [BtoVm.JMP, 16, [3, BtoVm.END], null]]
	_vm.regs = [0, 3, 0, 0, BtoVm.STACK_TOP, 0, 0xE200, 0xE300]
	_vm.pc = 0
	_vm._run()
	_expect("movsw + rep movsw", [_vm._r16(0xE300), _vm._r16(0xE302), _vm._r16(0xE304), _vm._r16(0xE306), _vm.regs[1], _vm.regs[6], _vm.regs[7]], [0x1000, 0x1001, 0x1002, 0x1003, 0, 0xE208, 0xE308])
	_vm.program = [[BtoVm.INC, 16, ax, null], [BtoVm.LOOP, 16, [3, 0], null], [BtoVm.JMP, 16, [3, BtoVm.END], null]]
	_vm.regs = [0, 5, 0, 0, BtoVm.STACK_TOP, 0, 0, 0]
	_vm.pc = 0
	_vm._run()
	_expect("loop runs cx times", [_vm.regs[0], _vm.regs[1]], [5, 0])
	_string_ops()
	_calls_and_table_jump()
	# an ss: override with bx as base (audio_map_song_instruments) against ds
	_vm.program = [[BtoVm.MOV, 8, [2, 3, -1, -10, 3], [0, 8]], [BtoVm.MOV, 8, [2, 3, -1, -10, 0], [0, 9]], [BtoVm.JMP, 16, [3, BtoVm.END], null]]
	_vm.regs = [0x55, 0x66, 0, 0xE110, BtoVm.STACK_TOP, 0, 0, 0]
	_vm.ds = 0x100
	_vm.ss = 0
	_vm.pc = 0
	_vm._run()
	_expect("ss: override", _vm.mem[0xE106], 0x55)
	_expect("ds without override", _vm.mem[0x1000 + 0xE106], 0x66)
	_vm.ds = 0
	_vm.program = BtoData.PROGRAM


## Runs `program` from its first instruction, with the registers `regs`.
func _run_program(program: Array, regs: Array[int]) -> void:
	_vm.program = program
	_vm.regs = regs
	_vm.es = 0
	_vm.ds = 0
	_vm.pc = 0
	_vm._run()
	_vm.program = BtoData.PROGRAM


## `code` at the start, then stops, then `routine` at instruction `at`; a
## call or jump that misses `at` ends with ax unchanged.
func _program_with_routine(code: Array, at: int, routine: Array) -> Array:
	var program := []
	program.resize(at + routine.size())
	program.fill([BtoVm.JMP, 16, [3, BtoVm.END], null])
	for i in code.size():
		program[i] = code[i]
	for i in routine.size():
		program[at + i] = routine[i]
	return program


## movsb, rep movsb and repne scasb, with the cx, si, di and flags they leave.
func _string_ops() -> void:
	for i in 4:
		_vm._wb(0xE210 + i, 0x11 * (i + 1))
		_vm._wb(0xE310 + i, 0)
	_run_program([[BtoVm.MOVSB, 16, null, null], [BtoVm.REPMOVSB, 16, null, null], [BtoVm.JMP, 16, [3, BtoVm.END], null]],
		[0, 3, 0, 0, BtoVm.STACK_TOP, 0, 0xE210, 0xE310])
	_expect("movsb + rep movsb", [_vm.mem[0xE310], _vm.mem[0xE311], _vm.mem[0xE312], _vm.mem[0xE313], _vm.regs[1], _vm.regs[6], _vm.regs[7]],
		[0x11, 0x22, 0x33, 0x44, 0, 0xE214, 0xE314])
	for i in 5:
		_vm._wb(0xE400 + i, 5 + i)
	var scan := [[BtoVm.REPNESCASB, 16, null, null], [BtoVm.JMP, 16, [3, BtoVm.END], null]]
	_run_program(scan, [7, 5, 0, 0, BtoVm.STACK_TOP, 0, 0, 0xE400])
	_expect("repne scasb finds al", [_vm.regs[1], _vm.regs[7], _flags()], [2, 0xE403, "c0 z1 s0 o0"])
	_run_program(scan, [0x55, 5, 0, 0, BtoVm.STACK_TOP, 0, 0, 0xE400])
	_expect("repne scasb runs out", [_vm.regs[1], _vm.regs[7], _flags()], [0, 0xE405, "c0 z0 s0 o0"])
	_run_program(scan, [7, 0, 0, 0, BtoVm.STACK_TOP, 0, 0, 0xE400])
	_expect("repne scasb with cx 0", _vm.regs[7], 0xE400)


## Each call goes to a routine that sets ax to 7 and returns, then bx is set to
## 5; and a jump through a table of the real program's targets.
func _calls_and_table_jump() -> void:
	var end := [BtoVm.JMP, 16, [3, BtoVm.END], null]
	var set_bx := [BtoVm.MOV, 16, [0, 3], [1, 5]]
	var set_ax := [BtoVm.MOV, 16, [0, 0], [1, 7]]
	var driver_offset: int = BtoData.DRIVERS["ad15"].keys()[1]
	var driver_pc: int = BtoData.DRIVERS["ad15"][driver_offset]
	_vm._w16(0xE420, 4)
	_vm._w16(0xE422, BtoVm.CODE_SEG)
	_vm._w16(0xE424, driver_offset)
	_vm._w16(0xE426, BtoVm.DRIVER_SEG)
	var near := [BtoVm.RETN, 16, null, null]
	var far := [BtoVm.RETF, 16, null, null]
	# [name, program, dx]
	var calls := [
		["call and retn", _program_with_routine([[BtoVm.CALL, 16, [3, 4], null], set_bx, end], 4, [set_ax, near]), 0],
		["callnear and retn", _program_with_routine([[BtoVm.CALLNEAR, 16, [0, 2], null], set_bx, end], driver_pc, [set_ax, near]), driver_offset],
		["callfar and retf", _program_with_routine([[BtoVm.CALLFAR, 16, [2, -1, -1, 0xE420, 0], null], set_bx, end], 4, [set_ax, far]), 0],
		["callfar to the driver", _program_with_routine([[BtoVm.CALLFAR, 16, [2, -1, -1, 0xE424, 0], null], set_bx, end], driver_pc, [set_ax, far]), 0],
	]
	for c in calls:
		_run_program(c[1], [0, 0, c[2], 0, BtoVm.STACK_TOP, 0, 0, 0])
		_expect(c[0], [_vm.regs[0], _vm.regs[3], _vm.regs[4]], [7, 5, BtoVm.STACK_TOP])
	var table: Array = BtoData.TABLES["bto_branches"]
	for i in [0, 1, 2, 5]:
		var program := _program_with_routine([[BtoVm.JMP, 16, [4, "bto_branches", 3], null], [BtoVm.MOV, 16, [0, 0], [1, 1]], end], table[i], [set_ax, end])
		_run_program(program, [0, 0, 0, i * 2, BtoVm.STACK_TOP, 0, 0, 0])
		_expect("jump through table entry %d" % i, _vm.regs[0], 7)
	# the same jump indexed by cx
	var program := _program_with_routine([[BtoVm.JMP, 16, [4, "bto_branches", 1], null], [BtoVm.MOV, 16, [0, 0], [1, 1]], end], table[3], [set_ax, end])
	_run_program(program, [0, 6, 0, 0, BtoVm.STACK_TOP, 0, 0, 0])
	_expect("jump through a table by cx", _vm.regs[0], 7)


func _jumps() -> void:
	var rules := {
		BtoVm.JZ: func(c, z, s, o): return z, BtoVm.JNZ: func(c, z, s, o): return not z,
		BtoVm.JL: func(c, z, s, o): return s != o, BtoVm.JLE: func(c, z, s, o): return z or s != o,
		BtoVm.JG: func(c, z, s, o): return not z and s == o, BtoVm.JGE: func(c, z, s, o): return s == o,
		BtoVm.JB: func(c, z, s, o): return c, BtoVm.JBE: func(c, z, s, o): return c or z,
		BtoVm.JA: func(c, z, s, o): return not c and not z, BtoVm.JNB: func(c, z, s, o): return not c,
		BtoVm.JNS: func(c, z, s, o): return not s,
	}
	for op in rules:
		for bits in 16:
			var c := (bits & 1) != 0
			var z := (bits & 2) != 0
			var s := (bits & 4) != 0
			var o := (bits & 8) != 0
			# taken: skips the instruction that sets ax to 1
			_vm.program = [[op, 16, [3, 2], null], [BtoVm.MOV, 16, [0, 0], [1, 1]], [BtoVm.JMP, 16, [3, BtoVm.END], null]]
			_vm.regs = [0, 0, 0, 0, BtoVm.STACK_TOP, 0, 0, 0]
			_vm.cf = c
			_vm.zf = z
			_vm.sf = s
			_vm.of = o
			_vm.pc = 0
			_vm._run()
			_expect("%s with %d%d%d%d" % [BtoData.OPS[op], int(c), int(z), int(s), int(o)], _vm.regs[0] == 0, rules[op].call(c, z, s, o))
	_vm.program = BtoData.PROGRAM


func _s16(v: int) -> int:
	v &= 0xFFFF
	return v - 0x10000 if v >= 0x8000 else v


func _read_matrix(at: int) -> PackedInt32Array:
	var m := PackedInt32Array()
	for i in 9:
		m.append(_vm._r16s(at + i * 2))
	return m


func _write_matrix(at: int, m: PackedInt32Array) -> void:
	for i in 9:
		_vm._w16(at + i * 2, m[i])


## The native helpers against the original's code for them.
func _helpers() -> void:
	var rng := RandomNumberGenerator.new()
	rng.seed = 12345
	for a in range(-2100, 2101):
		_vm.call_proc("sin_fast", [a & 0xFFFF])
		_expect("sin_fast %d" % a, _s16(_vm.regs[0]), BtoVm.sin_fast(a))
		_vm.call_proc("cos_fast", [a & 0xFFFF])
		_expect("cos_fast %d" % a, _s16(_vm.regs[0]), BtoVm.sin_fast(a + 0x100))
	var pairs := []
	for z in range(-40, 41, 4):
		for y in range(-40, 41, 4):
			pairs.append([z, y])
	for edge in [0, 1, -1, 255, 256, 257, 1000, -1000, 16383, 16384, 32767, -32767]:
		for other in [0, 1, -1, 3, 256, 1000, -1000, 32767]:
			pairs.append([edge, other])
			pairs.append([other, edge])
	for i in 20000:
		var scale := [20, 300, 5000, 32767][i % 4] as int
		pairs.append([rng.randi_range(-scale, scale), rng.randi_range(-scale, scale)])
	for p in pairs:
		_vm.call_proc("polarAngle", [p[0] & 0xFFFF, p[1] & 0xFFFF])
		_expect("polarAngle %d %d" % [p[0], p[1]], _s16(_vm.regs[0]), _s16(BtoVm.polar_angle(p[0], p[1])))
		_vm.call_proc("polarRadius2D", [p[0] & 0xFFFF, p[1] & 0xFFFF])
		_expect("polarRadius2D %d %d" % [p[0], p[1]], _vm.regs[0] & 0xFFFF, BtoVm.polar_radius(p[0], p[1]) & 0xFFFF)
		_vm.call_proc("multiply_and_scale", [p[0] & 0xFFFF, p[1] & 0xFFFF])
		_expect("multiply_and_scale %d %d" % [p[0], p[1]], _s16(_vm.regs[0]), _s16(BtoVm.multiply_and_scale(p[0], p[1])))
	for a in range(-1100, 1101):
		for name in ["mat_rot_x", "mat_rot_y", "mat_rot_z"]:
			_vm.call_proc(name, [MATRIX_OUT, a & 0xFFFF])
			var want := Mat14.rot_x(a) if name == "mat_rot_x" else (Mat14.rot_y(a) if name == "mat_rot_y" else Mat14.rot_z(a))
			_expect("%s %d" % [name, a], _read_matrix(MATRIX_OUT), want)
	# the constant Y matrices the original's init fills in
	for entry in [["mat_y0", 0], ["mat_y100", 0x100], ["mat_y200", 0x200], ["mat_y300", 0x300]]:
		_vm.call_proc("mat_rot_y", [BtoData.SYMBOLS[entry[0]], entry[1]])
	for i in 6000:
		var z := rng.randi_range(-1100, 1100) if i % 5 != 0 else 0
		var x := rng.randi_range(-1100, 1100) if i % 7 != 0 else 0
		var y := rng.randi_range(-1100, 1100) if i % 11 != 0 else 0
		var flag := i & 1
		_vm.call_proc("mat_rot_zxy", [z & 0xFFFF, x & 0xFFFF, y & 0xFFFF, flag])
		var got := _read_matrix(_vm.regs[0])
		var want := Mat14.rot_zxy(z, x, y, flag)
		_expect("mat_rot_zxy %d %d %d %d" % [z, x, y, flag], got, want)
		# the same matrix times a vector, and times another rotation
		var v := Vector3i(rng.randi_range(-9000, 9000), rng.randi_range(-9000, 9000), rng.randi_range(-9000, 9000))
		_write_matrix(MATRIX_A, want)
		_vm._w16(VEC_IN, v.x)
		_vm._w16(VEC_IN + 2, v.y)
		_vm._w16(VEC_IN + 4, v.z)
		_vm.call_proc("mat_mul_vector", [VEC_IN, MATRIX_A, VEC_OUT])
		var out := Mat14.mul_vector(v, want)
		_expect("mat_mul_vector %s" % str(v), Vector3i(_vm._r16s(VEC_OUT), _vm._r16s(VEC_OUT + 2), _vm._r16s(VEC_OUT + 4)), Vector3i(_s16(out.x), _s16(out.y), _s16(out.z)))
		var other := Mat14.rot_zxy(rng.randi_range(-1100, 1100), rng.randi_range(-1100, 1100), rng.randi_range(-1100, 1100), 0)
		_write_matrix(MATRIX_B, other)
		_vm.call_proc("mat_multiply", [MATRIX_A, MATRIX_B, MATRIX_OUT])  # right, left, out
		_expect("mat_multiply", _read_matrix(MATRIX_OUT), Mat14.multiply(other, want))
	# the C runtime's long multiply and divide against their definitions
	for i in 20000:
		var a := rng.randi_range(-0x7FFFFFFF, 0x7FFFFFFF) if i % 3 != 0 else rng.randi_range(-70000, 70000)
		var b := rng.randi_range(-0x7FFFFFFF, 0x7FFFFFFF) if i % 4 != 0 else rng.randi_range(-70000, 70000)
		if b == 0:
			b = 7
		var args := [a & 0xFFFF, (a >> 16) & 0xFFFF, b & 0xFFFF, (b >> 16) & 0xFFFF]
		_vm.call_proc("__aFlmul", args)
		_expect("__aFlmul %d %d" % [a, b], _vm.regs[0] | (_vm.regs[2] << 16), (a * b) & 0xFFFFFFFF)
		_vm.call_proc("__aFldiv", args)
		var q := absi(a) / absi(b)
		if (a < 0) != (b < 0):
			q = -q
		_expect("__aFldiv %d %d" % [a, b], _vm.regs[0] | (_vm.regs[2] << 16), q & 0xFFFFFFFF)
		_vm.call_proc("__aFuldiv", args)
		_expect("__aFuldiv %d %d" % [a, b], _vm.regs[0] | (_vm.regs[2] << 16), ((a & 0xFFFFFFFF) / (b & 0xFFFFFFFF)) & 0xFFFFFFFF)


## Jumps on a flag the VM leaves unmodelled after the last flag-setting op.
func _scan() -> void:
	var setters := [BtoVm.ADD, BtoVm.SUB, BtoVm.CMP, BtoVm.TEST, BtoVm.OR, BtoVm.AND, BtoVm.XOR, BtoVm.NEG, BtoVm.INC, BtoVm.DEC,
		BtoVm.SHL, BtoVm.SAR, BtoVm.SHR, BtoVm.ADC, BtoVm.SBB, BtoVm.IMUL, BtoVm.MUL, BtoVm.IDIV, BtoVm.DIV, BtoVm.RCR, BtoVm.RCL, BtoVm.CALL]
	var uses_overflow := [BtoVm.JL, BtoVm.JLE, BtoVm.JG, BtoVm.JGE]
	var uses_zero_sign := [BtoVm.JZ, BtoVm.JNZ, BtoVm.JL, BtoVm.JLE, BtoVm.JG, BtoVm.JGE, BtoVm.JBE, BtoVm.JA, BtoVm.JNS]
	var hazards := 0
	var last := -1
	for i in BtoData.PROGRAM.size():
		var op: int = BtoData.PROGRAM[i][0]
		if ((op >= BtoVm.JZ and op <= BtoVm.JNB) or op == BtoVm.JNS) and last >= 0:
			var bad := false
			if last in [BtoVm.SHL, BtoVm.SAR, BtoVm.SHR] and op in uses_overflow:
				bad = true
			if last in [BtoVm.IMUL, BtoVm.MUL, BtoVm.IDIV, BtoVm.DIV, BtoVm.CALL] and op in uses_zero_sign:
				bad = true
			if last in [BtoVm.RCR, BtoVm.RCL] and op in uses_overflow:
				bad = true
			if bad:
				hazards += 1
				if hazards <= 20:
					print("flag hazard at instruction %d: %s after %s" % [i, BtoData.OPS[op], BtoData.OPS[last]])
		if op in setters:
			last = op
	_expect("jumps reading an unmodelled flag", hazards, 0)


## A BtoVm whose _run() runs in the C++ interpreter, its state copied in and
## back out.
class NativeShim extends BtoVm:
	var native: Object = ClassDB.instantiate("NativeSound")
	var refused := ""  # what set_program refused, over all runs

	func _init() -> void:
		super()
		NativeProgram.load_into(native)

	func _run() -> void:
		var natives := PackedStringArray()
		refused += native.set_program(NativeProgram.pack(program, natives), natives)
		native.set_memory(mem)
		native.set_regs(PackedInt32Array(regs))
		native.set_flags(int(cf) | (int(zf) << 1) | (int(sf) << 2) | (int(of) << 3))
		native.set_seg(0, es)
		native.set_seg(2, ds)
		native.set_seg(3, ss)
		native.run_from(pc)
		mem = native.get_memory()
		regs.assign(Array(native.get_regs()))
		var f: int = native.get_flags()
		cf = f & 1 != 0
		zf = f & 2 != 0
		sf = f & 4 != 0
		of = f & 8 != 0
		es = native.seg(0)
		ds = native.seg(2)
		ss = native.seg(3)


## The C++ interpreter's natives against BtoVm's, each called by the same
## one-instruction program with the same words on the stack.
func _native_helpers(native: Object) -> void:
	var gd := BtoVm.new()
	var rng := RandomNumberGenerator.new()
	rng.seed = 12345
	var inputs := []
	for a in range(-2100, 2101, 7):
		inputs.append([a & 0xFFFF, 0, 0, 0])
	for edge in [0, 1, -1, 255, 256, 257, 1000, -1000, 16383, 16384, 32767, -32767]:
		for other in [0, 1, -1, 3, 256, 1000, -1000, 32767]:
			inputs.append([edge & 0xFFFF, other & 0xFFFF, 0, 0])
			inputs.append([other & 0xFFFF, edge & 0xFFFF, 0, 0])
	for i in 5000:
		var scale := [20, 300, 5000, 32767][i % 4] as int
		var w := []
		for k in 4:
			w.append(rng.randi_range(-scale, scale) & 0xFFFF)
		if w[2] == 0 and w[3] == 0:
			w[2] = 7  # never divide by 0
		inputs.append(w)
	var sp := BtoVm.STACK_TOP - 16
	native.set_memory(gd.mem)
	for name in ["sin_fast", "cos_fast", "multiply_and_scale", "polarAngle", "polarRadius2D", "__aFlmul", "__aFldiv", "__aFuldiv"]:
		var prog := [[BtoVm.CALL, 16, [5, name], null], [BtoVm.JMP, 16, [3, BtoVm.END], null]]
		gd.program = prog
		var natives := PackedStringArray()
		_expect("native set_program of " + name, native.set_program(NativeProgram.pack(prog, natives), natives), "")
		for w in inputs:
			for k in 4:
				gd._w16(sp + k * 2, w[k])
				native.w16(sp + k * 2, w[k])
			gd.regs = [0, 0, 0, 0, sp, 0, 0, 0]
			native.set_regs(PackedInt32Array([0, 0, 0, 0, sp, 0, 0, 0]))
			gd.pc = 0
			gd._run()
			native.run_from(0)
			_expect("%s %s" % [name, str(w)], [native.reg(0), native.reg(2), native.reg(4)], [gd.regs[0], gd.regs[2], gd.regs[4]])


## Runs BtoVm.NATIVE_ROUTINES in GDScript and in NativeTrack, track_setup on
## TRACKS and the rest on DEFAULT.TRK, and expects the same results and memory.
func _track_routines() -> void:
	var dir := OS.get_environment("STUNTS_DIR")
	var pre := ResFile.load_file(dir + "GAME.PRE")
	_expect("GAME.PRE loads", pre != null, true)
	if pre == null:
		return
	var with_native: BtoVm
	var gd_only: BtoVm
	for name in TRACKS:
		var track := Track.load_file(dir + name)
		_expect(name + " loads", track != null, true)
		if track == null:
			return
		var native_map := TrackMap.create(track, pre.chunks["wall"], pre.chunks["plan"])
		with_native = native_map.vm
		_expect("NativeTrack attached", with_native.native_track != null, true)
		# the reference, TrackMap.create's steps on a BtoVm without NativeTrack
		gd_only = BtoVm.new()
		gd_only.planes = native_map.planes
		gd_only.load_planes(pre.chunks["plan"])
		gd_only.load_track(native_map.items, native_map.terrain, native_map.walls)
		_expect(name + " track_setup", native_map.setup_error, gd_only.track_setup())
		gd_only.set_byte("state.game_inputmode", 1)
		with_native.sync()
		_expect(name + " memory after track_setup", with_native.mem == gd_only.mem, true)
	var spacing := 1531
	for x in range(0, Track.SIZE * 1024, spacing):
		for z in range(0, Track.SIZE * 1024, spacing):
			for y in [0, 300, 900]:
				var pos := Vector3i(x, y, z)
				var prev := pos - Vector3i(13, -5, 29)
				_expect("probe %s" % str(pos), with_native.probe_track_object(pos, prev), gd_only.probe_track_object(pos, prev))
			var piece := (x + z) % maxi(1, gd_only.get_var("track_pieces_counter"))
			_expect("detect_penalty %d %d" % [x, z], with_native.detect_penalty(x, z, piece), gd_only.detect_penalty(x, z, piece))
	for col in Track.SIZE:
		for row in Track.SIZE:
			_expect("auxiliary_objects %d %d" % [col, row], with_native.auxiliary_objects(col, row), gd_only.auxiliary_objects(col, row))
	for piece in gd_only.get_var("track_pieces_counter"):
		_expect("guide_points %d" % piece, with_native.guide_points(piece), gd_only.guide_points(piece))
	for index in 8:
		for step in 4:
			_expect("opponent_point %d %d" % [index, step], with_native.opponent_point(index, step), gd_only.opponent_point(index, step))
	for terrain in 18:
		for element in 256:
			_expect("subst_hillroad_track %d %d" % [terrain, element], with_native.substitute_hill_road(terrain, element), gd_only.substitute_hill_road(terrain, element))
	with_native.sync()
	_expect("memory after the routines", with_native.mem == gd_only.mem, true)
