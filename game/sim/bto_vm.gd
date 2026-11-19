class_name BtoVm
extends RefCounted
## Interpreter for the routines tools/gen_bto.py translated from the original assembly into BtoData:
## the track's (track_setup, build_track_object, subst_hillroad_track, bto_auxiliary1), the path's
## (detect_penalty, sub_18D60, load_opponent_data, setup_aero_trackdata), the sound engine's and its
## driver's (Sound), and for the tools' checks update_player_state, opponent_op, the rest of player_op
## and the camera's. 16 bit registers, the data segment at its real offsets, the track tables in a far
## segment laid out like the original's "trakdata" block, and the runtime helpers the routines call
## (sin, cos, polar angles, 32 bit multiply and divide, matrices, memory manager, files, timer)
## implemented natively. With a NativeTrack attached, call sync() before reading `mem`.

const END := 0xFFFF
const STACK_TOP := 0xFE00
## Free space above the data segment for the vectors passed to the routines.
const ARGS := 0xF000
const OBJECT_BUFFER := 0xF100
const MATRIX_SCRATCH := 0xF400
const FAR_SEGMENT := 0x1000
const FAR_LINEAR := FAR_SEGMENT << 4
## restunts.c: the "trakdata" allocation, in order, with each table's size.
const TRAKDATA := [
	["td01_track_file_cpy", 0x70A], ["td02_penalty_related", 0x70A], ["trackdata3", 0x70A],
	["td04_aerotable_pl", 0x80], ["td05_aerotable_op", 0x80], ["trackdata6", 0x80], ["trackdata7", 0x80],
	["td08_direction_related", 0x60], ["trackdata9", 0x180], ["td10_track_check_rel", 0x120],
	["td11_highscores", 0x16C], ["trackdata12", 0xF0], ["td13_rpl_header", 0x1A],
	["td14_elem_map_main", 0x385], ["td15_terr_map_main", 0x385], ["td16_rpl_buffer", 0x2EE0],
	["td17_trk_elem_ordered", 0x385], ["trackdata18", 0x385], ["trackdata19", 0x385],
	["td20_trk_file_appnd", 0x7AC], ["td21_col_from_path", 0x385], ["td22_row_from_path", 0x385],
	["trackdata23", 0x30],
]
const TCOMP_OFFSET := 0x6C00  # track_setup's "tcomp" work block, 0x380 bytes
const WALLS_OFFSET := 0x7000
const PLANES_OFFSET := 0x7600  # GAME.PRE's `plan` chunk, 0x22 bytes per plane (planptr)
## An opponent's OPPn.PRE chunks for load_opponent_data: `sped` here, `path` at +0x100, `nam` at +0x200;
## a car's `simd` at +0x300 for setup_aero_trackdata. After the planes, which end at 0xBD30.
const OPPONENT_OFFSET := 0xC000
## The whole far segment: detect_penalty reads td01_track_file_cpy[-1] at a path's end, whose offset wraps to
## 0xFFFE, a word of a resource the original loaded after the trakdata (LegacyLayout.penalty_route_word).
const FAR_SIZE := 0x10000
## Where load_opponent puts the opponent's whole resource, after OPPONENT_OFFSET.
const OPPONENT_MEMORY := 0x800
const PENALTY_ALIAS := FAR_LINEAR + 0xFFFE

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
const LEA := 36
const MOVSW := 37
const IDIV := 38
const RCR := 39
const DIV := 40
const REPMOVSW := 41
const MUL := 42
const RCL := 43
const LOOP := 44
const NOP := 45
const JNS := 46
# the sound engine and the sound driver
const LDS := 47
const MOVSB := 48
const REPNESCASB := 49
const NOT := 50
const IN := 51
const OUT := 52
const STC := 53
const CLC := 54
const RETN := 55
const CALLFAR := 56
const CALLNEAR := 57
# the MT-32 driver
const ROL := 58
const REPMOVSB := 59

## The segment of every translated routine of the game: a far pointer CODE_SEG:pc calls that routine.
const CODE_SEG := 0xC0DE
## Where the sound driver (.DRV) is loaded: a far pointer DRIVER_SEG:offset calls its code at that offset.
const DRIVER_SEG := 0x2000
## Files the sound engine loads (file_load_binary_nofatal) go here, each at a segment of its own.
const HEAP_SEG := 0x2200
const SOUND_MEMORY := 0x60000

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
var _opp_chunks := {"sped": 0, "path": 0x100, "simd": 0x300}  # locate_shape_alt's chunks, from OPPONENT_OFFSET
var es := 0
var ds := 0
var ss := 0
var cs := CODE_SEG
## I/O ports (the sound driver's): port_in(port) -> byte, port_out(port, byte). Unset: reads give 0.
var port_in := Callable()
var port_out := Callable()
## The sound engine's timer callbacks (timer_reg_callback), [offset, segment] far pointers.
var timer_callbacks: Array = []
## The original's timer waits (timer_copy_counter, timer_wait_for_dx on timer_callback_counter, which
## timer_tick adds 1 to as the interrupt does). With `timer_waits` on (a machine whose samples are
## being made), a routine that waits for a count not yet reached pauses (`waiting`) with its registers
## kept; timer_tick runs the callbacks below its stack and then lets it go on. Off, the waits pass at
## once.
var timer_waits := false
var waiting := false
var _blocked := false
var _paused := []
## Loads a file of the game folder by name for the sound engine (file_load_binary_nofatal): -> bytes, empty if missing.
var file_loader := Callable()
var _heap := HEAP_SEG
var _far := {}  # trakdata table name -> linear address
var trace: Array[int] = []
var camera_bp := 0
var tracing := false
## The instructions being run: the translated routines, or a few instructions set by game/tools/test_vm.gd.
var program: Array = BtoData.PROGRAM
## The jump tables and the sound driver's offsets -> program counters (BtoData's, or copies: see enable_sound).
var tables: Dictionary = BtoData.TABLES
var driver: Dictionary = BtoData.DRIVERS["ad15"]
## Debugging: pc -> bp offsets of local words to record in watch_log when tracing passes that pc.
var watches := {}
var watch_log: Array = []
## NativeTrack (native/src/native_track.h, when the native library is there): build_track_object in
## the C++ interpreter, for probe_track_object. Its memory is a copy of `mem`: set again before a
## probe when `mem` has changed (_native_stale), and the bytes the probes wrote come back into `mem`
## (sync) before anything here reads or runs on it (_native_writes). Code reading `mem` directly
## calls sync first.
var native_track: Object = null
var _native_stale := true
var _native_writes := false
static var _probe_spec := PackedInt32Array()
## What probe_track_object returns, in order: [variable, unsigned byte (else a signed word)].
const PROBE_RESULTS := [
	["current_surf_type", true], ["planindex", false], ["wallindex", false], ["wallHeight", false],
	["elRdWallRelated", false], ["terrainHeight", false], ["elem_xCenter", false], ["elem_zCenter", false],
	["byte_4392C", true], ["wallOrientation", false], ["wallStartX", false], ["wallStartZ", false],
]


func _init() -> void:
	mem = Marshalls.base64_to_raw(BtoData.IMAGE)
	if _atan_table.is_empty():  # here, not on first use: the sound's interpreter runs on another thread
		_load_atan_table(mem)
	mem.resize(FAR_LINEAR + FAR_SIZE)
	var offset := 0
	for entry in TRAKDATA:
		_far[entry[0]] = FAR_LINEAR + offset
		_w16(_sym(entry[0]), offset)
		_w16(_sym(entry[0]) + 2, FAR_SEGMENT)
		offset += entry[1]
	_w16(_sym("wallptr"), WALLS_OFFSET)
	_w16(_sym("wallptr") + 2, FAR_SEGMENT)
	_w16(_sym("planptr"), PLANES_OFFSET)
	_w16(_sym("planptr") + 2, FAR_SEGMENT)
	# restunts.c init_row_tables
	for i in 30:
		_w16(_sym("trackrows") + i * 2, 30 * (29 - i))
		_w16(_sym("terrainrows") + i * 2, 30 * i)
		_w16(_sym("trackpos") + i * 2, (29 - i) << 10)
		_w16(_sym("trackpos2") + i * 2, i << 10)
		_w16(_sym("trackcenterpos") + i * 2, ((29 - i) << 10) + 0x200)
		_w16(_sym("terrainpos") + i * 2, i << 10)
		_w16(_sym("terraincenterpos") + i * 2, (i << 10) + 0x200)
		_w16(_sym("trackcenterpos2") + i * 2, (i << 10) + 0x200)


## The word detect_penalty reads at td01_track_file_cpy[-1] (LegacyLayout.penalty_route_word).
func set_penalty_route_word(word: int) -> void:
	_touch()
	_w16(PENALTY_ALIAS, word & 0xFFFF)


## Runs build_track_object in NativeTrack from now on, if the native library is there.
func attach_native() -> bool:
	if not ClassDB.class_exists("NativeTrack"):
		return false
	sync()
	native_track = ClassDB.instantiate("NativeTrack")
	native_track.set_memory(mem)
	NativeProgram.load_program(native_track)
	if _probe_spec.is_empty():
		for r in PROBE_RESULTS:
			_probe_spec.append(_sym(r[0]) * 2 + (1 if r[1] else 0))
	native_track.set_results(_probe_spec)
	_native_stale = false
	return true


## Puts the bytes NativeTrack wrote since the last sync into `mem`.
func sync() -> void:
	if _native_writes:
		mem = native_track.merge_writes(mem)
		_native_writes = false


## sync, before `mem` is written: NativeTrack's copy is old from now on.
func _touch() -> void:
	if _native_writes:
		sync()
	_native_stale = true


## build_track_object for a wheel at `pos` that came from `prev` (TrackMap.probe3), in NativeTrack
## when attached: PROBE_RESULTS' values after it.
func probe_track_object(pos: Vector3i, prev: Vector3i) -> PackedInt32Array:
	if native_track == null:
		build_track_object(pos, prev)
		var out := PackedInt32Array()
		for r in PROBE_RESULTS:
			out.append(mem[_sym(r[0])] if r[1] else _r16s(_sym(r[0])))
		return out
	if _native_stale:
		sync()
		native_track.set_memory(mem)
		_native_stale = false
	_native_writes = true
	return native_track.build_track_object(BtoData.ENTRY["build_track_object"], ARGS, PackedInt32Array([pos.x, pos.y, pos.z, prev.x, prev.y, prev.z]))


## Copies a track in, as the original's maps: `items` in file order, `terrain`
## reversed row by row (TrackMap's order), put back in file order here.
func load_track(items: PackedByteArray, terrain: PackedByteArray, walls: Array[Vector3i]) -> void:
	_touch()
	var item_map: int = _far["td14_elem_map_main"]
	var terrain_map: int = _far["td15_terr_map_main"]
	for i in items.size():
		mem[item_map + i] = items[i]
	for row in 30:
		for col in 30:
			mem[terrain_map + row * 30 + col] = terrain[(29 - row) * 30 + col]
	for i in walls.size():
		var a := FAR_LINEAR + WALLS_OFFSET + i * 6
		_w16(a, walls[i].x)
		_w16(a + 2, walls[i].y)
		_w16(a + 4, walls[i].z)


## Copies GAME.PRE's plane records where planptr points, for the translated plane routines.
func load_planes(chunk: PackedByteArray) -> void:
	_touch()
	for i in mini(chunk.size(), OPPONENT_OFFSET - PLANES_OFFSET):
		mem[FAR_LINEAR + PLANES_OFFSET + i] = chunk[i]


## Runs the original's track_setup; returns its error code (0 = valid track).
func track_setup() -> int:
	_start("track_setup", [])
	return _to_signed(regs[0], 16)


## detect_penalty (seg001.asm): which piece of the track path the car is on, from its position
## (car_posWorld1 lx, lz as whole 1/64 units) and the piece it was on. Returns
## {"found": ax, "piece": the piece, "counter": the penalty counter / -2 off the map}. It also
## updates state.game_startcol/2 and game_startrow/2 in the data segment.
func detect_penalty(lx: int, lz: int, piece: int) -> Dictionary:
	_touch()
	var at := _sym("state.playerstate.car_posWorld1.lx")
	_w16(at, lx & 0xFFFF)
	_w16(at + 2, (lx >> 16) & 0xFFFF)
	at = _sym("state.playerstate.car_posWorld1.lz")
	_w16(at, lz & 0xFFFF)
	_w16(at + 2, (lz >> 16) & 0xFFFF)
	_w16(ARGS + 0x40, piece)
	_w16(ARGS + 0x42, 0)
	_start("detect_penalty", [ARGS + 0x40, ARGS + 0x42])
	return {"found": regs[0] & 0xFF, "piece": _r16s(ARGS + 0x40), "counter": _r16s(ARGS + 0x42)}


## sub_18D60: the next guide point of path piece `piece` after `step` points (the original's
## car_vec_unk3 for the player). Returns {"done": al, "point": Vector3i, "word12": the word it writes at
## +12h of its output, which is field_B6 when the output is car_vec_unk3}. It also writes two vectors
## at +6 and +0Ch (car_vec_unk4/5); only the opponent's are ever read, so they are not returned.
func guide_point(piece: int, step: int) -> Dictionary:
	_start("sub_18D60", [piece, ARGS + 0x50, step & 0xFF, 0])
	return {"done": regs[0] & 0xFF, "point": Vector3i(_r16s(ARGS + 0x50), _r16s(ARGS + 0x52), _r16s(ARGS + 0x54)), "word12": _r16s(ARGS + 0x50 + 0x12)}


## td01_track_file_cpy / td02_penalty_related entry `piece` (word tables of the path).
func path_link(table: String, piece: int) -> int:
	return far_s16(table, piece * 2)


## bto_auxiliary1: the solid objects on tile (col, tile_south), as world positions.
func auxiliary_objects(col: int, tile_south: int) -> Array[Vector3i]:
	_start("bto_auxiliary1", [col, tile_south, OBJECT_BUFFER])
	var result: Array[Vector3i] = []
	for i in _to_signed(regs[0], 16):
		var a := OBJECT_BUFFER + i * 6
		result.append(Vector3i(_r16s(a), _r16s(a + 2), _r16s(a + 4)))
	return result


func far_byte(table: String, index: int) -> int:
	if _native_writes:
		sync()
	return mem[_far[table] + index]


func far_s16(table: String, byte_offset: int) -> int:
	if _native_writes:
		sync()
	return _r16s(_far[table] + byte_offset)


func set_far_byte(table: String, index: int, value: int) -> void:
	_touch()
	mem[_far[table] + index] = value & 0xFF


func set_far_word(table: String, byte_offset: int, value: int) -> void:
	_touch()
	_w16(_far[table] + byte_offset, value)


## Runs build_track_object for a wheel at `pos` that came from `prev`.
func build_track_object(pos: Vector3i, prev: Vector3i) -> void:
	_touch()
	var args := ARGS
	for i in 3:
		_w16(args + i * 2, pos[i])
		_w16(args + 6 + i * 2, prev[i])
	_start("build_track_object", [args, args + 6])


func substitute_hill_road(terrain: int, element: int) -> int:
	_start("subst_hillroad_track", [terrain, element])
	return regs[0] & 0xFFFF


func get_var(name: String) -> int:
	if _native_writes:
		sync()
	return _r16s(_sym(name))


func get_byte(name: String) -> int:
	if _native_writes:
		sync()
	return mem[_sym(name)]


## Signed word `index` of the data segment table `name` (e.g. trackpos).
func table_s16(name: String, index: int) -> int:
	if _native_writes:
		sync()
	return _r16s(_sym(name) + index * 2)


func set_var(name: String, value: int) -> void:
	_touch()
	_w16(_sym(name), value)


func set_dword(name: String, value: int) -> void:
	_touch()
	_w16(_sym(name), value & 0xFFFF)
	_w16(_sym(name) + 2, (value >> 16) & 0xFFFF)


func get_var_at(name: String, offset: int) -> int:
	if _native_writes:
		sync()
	return _r16s(_sym(name) + offset)


func set_var_at(name: String, offset: int, value: int) -> void:
	_touch()
	_w16(_sym(name) + offset, value)


## A byte at a linear address (writing `vm.mem[at]` from another object copies the whole memory).
func poke(at: int, value: int) -> void:
	_touch()
	mem[at] = value & 0xFF


## `bytes` at a linear address, in one pass over `mem` (no copy of the whole memory).
func write_bytes(at: int, bytes: PackedByteArray) -> void:
	_touch()
	for i in bytes.size():
		mem[at + i] = bytes[i]


func set_byte(name: String, value: int) -> void:
	_touch()
	mem[_sym(name)] = value & 0xFF


func _sym(name: String) -> int:
	return BtoData.SYMBOLS[name]


## Runs any translated routine with cdecl word arguments (tests); the result is in `regs`.
func call_proc(entry: String, args: Array) -> void:
	_start(entry, args)


func _start(entry: String, args: Array) -> void:
	call_at(BtoData.ENTRY[entry], args)


## call_proc with the routine's program counter.
func call_at(entry: int, args: Array) -> void:
	_touch()
	if waiting:
		finish_waits()  # its stack is where this call's goes
	regs = [0, 0, 0, 0, 0, 0, 0, 0]
	es = 0
	ds = 0
	ss = 0
	cs = CODE_SEG
	regs[4] = STACK_TOP
	# cdecl: last argument pushed first.
	for i in range(args.size() - 1, -1, -1):
		_push(args[i])
	_push(0)  # cs
	_push(END)
	pc = entry
	_run()
	_pause_if_blocked()


## timer_intr_callback: timer_callback_counter goes up by 1, the callbacks run, then a routine waiting
## on the count goes on.
func timer_tick() -> void:
	var at: int = _sym("timer_callback_counter")
	var count := ((_r16(at) | (_r16(at + 2) << 16)) + 1) & 0xFFFFFFFF
	_w16(at, count & 0xFFFF)
	_w16(at + 2, count >> 16)
	for cb in timer_callbacks.duplicate():
		call_far_proc(cb[0], cb[1], [])
	if waiting:
		resume()


## The waiting routine goes on from its wait, until it returns or waits again.
func resume() -> void:
	if not waiting:
		return
	regs = (_paused[0] as Array[int]).duplicate()
	zf = _paused[1]
	sf = _paused[2]
	of = _paused[3]
	cf = _paused[4]
	pc = _paused[5]
	es = _paused[6]
	ds = _paused[7]
	ss = _paused[8]
	cs = _paused[9]
	waiting = false
	_run()
	_pause_if_blocked()


## The waiting routine runs to its end with its remaining waits passing at once.
func finish_waits() -> void:
	var on := timer_waits
	timer_waits = false
	resume()
	timer_waits = on


func _pause_if_blocked() -> void:
	if not _blocked:
		return
	_blocked = false
	waiting = true
	_paused = [regs.duplicate(), zf, sf, of, cf, pc, es, ds, ss, cs]


func _run() -> void:
	var guard := 0
	while pc != END and not _blocked:
		guard += 1
		if guard > 50000000:  # the MT-32 song fade-out busy-waits about 12 million
			push_error("original routine did not finish")
			return
		var ins: Array = program[pc]
		if tracing:
			trace.append(pc)
			if watches.has(pc):
				var seen := [pc]
				for off in watches[pc]:
					# an int is a bp offset of a local word, a String a data segment symbol
					seen.append(_r16s(_sym(off)) if off is String else _r16s((regs[5] + off) & 0xFFFF))
				watch_log.append(seen)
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
			JNS:
				if not sf:
					pc = ins[2][1]
			ADD:
				var bits: int = ins[1]
				var a := _rd(ins[2], bits)
				var b := _rd(ins[3], bits)
				var r := a + b
				_add_flags(a, b, r, bits)
				_wr(ins[2], bits, r)
			SBB:
				var bits: int = ins[1]
				var a := _rd(ins[2], bits)
				var b := _rd(ins[3], bits)
				var mask := (1 << bits) - 1
				var borrow := 1 if cf else 0
				var sign := 1 << (bits - 1)
				var r := ((a & mask) - (b & mask) - borrow) & mask
				cf = (a & mask) < (b & mask) + borrow
				of = ((a ^ b) & (a ^ r) & sign) != 0
				_flags_zs(r, bits)
				_wr(ins[2], bits, r)
			ADC:
				var bits: int = ins[1]
				var a := _rd(ins[2], bits)
				var b := _rd(ins[3], bits)
				var mask := (1 << bits) - 1
				var carry := 1 if cf else 0
				var r := (a & mask) + (b & mask) + carry
				var sign := 1 << (bits - 1)
				cf = r > mask
				of = ((a ^ r) & (b ^ r) & sign) != 0
				_flags_zs(r & mask, bits)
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
				cs = _pop()
			RETN:
				pc = _pop()
			CALLFAR:
				_call_far(_ea(ins[2]))
			CALLNEAR:  # the sound driver's call through a table of its offsets
				_push(pc)
				var near_at := _rd(ins[2], 16)
				if driver.has(near_at):
					pc = driver[near_at]
				else:
					push_error("driver call to an offset not translated")
					pc = END
			LDS:
				var lds_at := _ea(ins[3])
				_wr(ins[2], 16, _r16(lds_at))
				ds = _r16(lds_at + 2)
			MOVSB:
				mem[regs[7] + (es << 4)] = mem[regs[6] + (ds << 4)]
				regs[6] = (regs[6] + 1) & 0xFFFF
				regs[7] = (regs[7] + 1) & 0xFFFF
			REPNESCASB:  # until cx runs out or al matches es:[di]
				while regs[1] != 0:
					regs[1] = (regs[1] - 1) & 0xFFFF
					var scanned: int = mem[regs[7] + (es << 4)]
					regs[7] = (regs[7] + 1) & 0xFFFF
					_sub_flags(regs[0] & 0xFF, scanned, 8)
					if zf:
						break
			NOT:
				_wr(ins[2], ins[1], ~_rd(ins[2], ins[1]))
			IN:
				var in_port := _rd(ins[3], 16)
				_wr(ins[2], 8, port_in.call(in_port) if port_in.is_valid() else 0)
			OUT:
				if port_out.is_valid():
					port_out.call(_rd(ins[2], 16), _rd(ins[3], 8))
			STC:
				cf = true
			CLC:
				cf = false
			SHL, SAR, SHR:
				_shift(op, ins)
			RCR:  # by 1 (the only count the translated routines use)
				var bits: int = ins[1]
				var a := _rd(ins[2], bits)
				var carry_in := (1 << (bits - 1)) if cf else 0
				cf = (a & 1) != 0
				_wr(ins[2], bits, ((a & ((1 << bits) - 1)) >> 1) | carry_in)
			DIV:  # unsigned dx:ax / 16 bit operand, or ax / 8 bit operand
				if ins[1] == 8:
					var divisor8 := _rd(ins[2], 8)
					if divisor8 == 0:
						push_error("division by zero in original routine")
						return
					var ax := regs[0]
					regs[0] = ((ax / divisor8) & 0xFF) | ((ax % divisor8) << 8)
					continue
				var dividend := regs[0] | (regs[2] << 16)
				var divisor := _rd(ins[2], 16)
				if divisor == 0:
					push_error("division by zero in original routine")
					return
				regs[0] = (dividend / divisor) & 0xFFFF
				regs[2] = (dividend % divisor) & 0xFFFF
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
				es = _r16(addr + 2)
			LEA:
				_wr(ins[2], 16, _ea(ins[3]))
			MOVSW:
				_w16(regs[7] + (es << 4), _r16(regs[6] + (ds << 4)))
				regs[6] = (regs[6] + 2) & 0xFFFF
				regs[7] = (regs[7] + 2) & 0xFFFF
			MUL:  # unsigned: ax * operand -> dx:ax, or al * operand -> ax
				if ins[1] == 8:
					var product8 := (regs[0] & 0xFF) * (_rd(ins[2], 8) & 0xFF)
					regs[0] = product8 & 0xFFFF
					cf = (product8 >> 8) != 0
				else:
					var product := regs[0] * _rd(ins[2], 16)
					regs[0] = product & 0xFFFF
					regs[2] = (product >> 16) & 0xFFFF
					cf = regs[2] != 0
				of = cf
			RCL:  # by 1
				var rcl_bits: int = ins[1]
				var rcl_a := _rd(ins[2], rcl_bits)
				var rcl_in := 1 if cf else 0
				cf = (rcl_a & (1 << (rcl_bits - 1))) != 0
				_wr(ins[2], rcl_bits, ((rcl_a << 1) | rcl_in) & ((1 << rcl_bits) - 1))
			ROL:  # by 1
				var rol_bits: int = ins[1]
				var rol_a := _rd(ins[2], rol_bits)
				cf = (rol_a & (1 << (rol_bits - 1))) != 0
				var rolled := ((rol_a << 1) | (1 if cf else 0)) & ((1 << rol_bits) - 1)
				of = ((rolled >> (rol_bits - 1)) & 1 == 1) != cf
				_wr(ins[2], rol_bits, rolled)
			REPMOVSB:  # rep movsb: cx bytes
				while regs[1] != 0:
					mem[regs[7] + (es << 4)] = mem[regs[6] + (ds << 4)]
					regs[6] = (regs[6] + 1) & 0xFFFF
					regs[7] = (regs[7] + 1) & 0xFFFF
					regs[1] = (regs[1] - 1) & 0xFFFF
			LOOP:
				regs[1] = (regs[1] - 1) & 0xFFFF
				if regs[1] != 0:
					pc = ins[2][1]
			NOP:
				pass
			REPMOVSW:  # repne movsw: cx words
				while regs[1] != 0:
					_w16(regs[7] + (es << 4), _r16(regs[6] + (ds << 4)))
					regs[6] = (regs[6] + 2) & 0xFFFF
					regs[7] = (regs[7] + 2) & 0xFFFF
					regs[1] = (regs[1] - 1) & 0xFFFF
			IDIV:
				var dividend := _to_signed(regs[0] | (regs[2] << 16), 32)
				var divisor := _to_signed(_rd(ins[2], 16), 16)
				if divisor == 0:
					push_error("division by zero in original routine")
					return
				var quotient := absi(dividend) / absi(divisor)
				if (dividend < 0) != (divisor < 0):
					quotient = -quotient
				regs[0] = quotient & 0xFFFF
				regs[2] = (dividend - quotient * divisor) & 0xFFFF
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
	else:  # table, indexed by bx unless another register is given
		pc = tables[target[1]][regs[target[2] if target.size() > 2 else 3] >> 1]


## A far call through the pointer at `at`: a translated routine (CODE_SEG) or the sound driver (DRIVER_SEG).
func _call_far(at: int) -> void:
	var offset := _r16(at)
	var segment := _r16(at + 2)
	_push(cs)
	_push(pc)
	if segment == CODE_SEG:
		pc = offset
	elif segment == DRIVER_SEG and driver.has(offset):
		cs = DRIVER_SEG
		pc = driver[offset]
	else:
		push_error("far call to %04X:%04X" % [segment, offset])
		pc = END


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
			regs[0] = multiply_and_scale(_r16s(regs[4]), _r16s(regs[4] + 2)) & 0xFFFF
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
		"__aFuldiv":
			var unum := _r16(regs[4]) | (_r16(regs[4] + 2) << 16)
			var uden := _r16(regs[4] + 4) | (_r16(regs[4] + 6) << 16)
			var uq := (unum / uden) if uden != 0 else 0
			regs[0] = uq & 0xFFFF
			regs[2] = (uq >> 16) & 0xFFFF
			regs[4] += 8
		"mat_rot_x", "mat_rot_y":
			# arguments: matrix to fill, angle
			var rot := Mat14.rot_x(_r16s(regs[4] + 2)) if target[1] == "mat_rot_x" else Mat14.rot_y(_r16s(regs[4] + 2))
			var rot_at := _r16(regs[4])
			for i in 9:
				_w16(rot_at + i * 2, rot[i])
		# both are called as `push cs; call near ptr`, so their arguments start one word up
		"update_crash_state":
			crash_calls.append(_r16s(regs[4] + 2))  # the kind; the routine itself is not run
			crash_flags.append(_r16s(regs[4] + 4))  # MplayerFlag: 0 the player, 1 the opponent
		"state_op_unk":
			pass  # the debris is Debris's; the routine itself is not run
		"mmgr_alloc_resbytes":
			regs[0] = TCOMP_OFFSET
			regs[2] = FAR_SEGMENT
		"mmgr_release":
			pass
		"mat_rot_zxy":
			# arguments z, x, y, flag; the matrix is returned in a scratch block
			var m := Mat14.rot_zxy(_r16s(regs[4]), _r16s(regs[4] + 2), _r16s(regs[4] + 4), _r16s(regs[4] + 6))
			for i in 9:
				_w16(MATRIX_SCRATCH + i * 2, m[i])
			regs[0] = MATRIX_SCRATCH
		"mat_mul_vector":
			var m := PackedInt32Array()
			for i in 9:
				m.append(_r16s(_r16(regs[4] + 2) + i * 2))
			var v_at := _r16(regs[4])
			var out := Mat14.mul_vector(Vector3i(_r16s(v_at), _r16s(v_at + 2), _r16s(v_at + 4)), m)
			var out_at := _r16(regs[4] + 4)
			_w16(out_at, out.x)
			_w16(out_at + 2, out.y)
			_w16(out_at + 4, out.z)
		"plane_origin_op":
			regs[0] = _plane_origin(_r16s(regs[4]), _r16s(regs[4] + 2), _r16s(regs[4] + 4), _r16s(regs[4] + 6)) & 0xFFFF
		"plane_rotate_op":
			_plane_rotate()
		# load_opponent_data's resource calls (far calls: arguments at sp); the chunks are at OPPONENT_OFFSET
		"file_load_resfile":
			regs[0] = OPPONENT_OFFSET
			regs[2] = FAR_SEGMENT
		"locate_text_res":
			regs[0] = OPPONENT_OFFSET + 0x200
			regs[2] = FAR_SEGMENT
		"locate_shape_alt":
			# a chunk of the resource set up at OPPONENT_OFFSET: "sped" +0, "path" +100h, "simd" +300h,
			# anything else (the car names "gnam", "gsna") an empty string at +700h
			var name_at := _r16(regs[4] + 4)
			var chunk := PackedByteArray([mem[name_at], mem[name_at + 1], mem[name_at + 2], mem[name_at + 3]]).get_string_from_ascii()
			regs[0] = OPPONENT_OFFSET + _opp_chunks.get(chunk, 0x700)
			regs[2] = FAR_SEGMENT
		"copy_string":
			var to := _r16(regs[4])
			var from := _r16(regs[4] + 2) + (_r16(regs[4] + 4) << 4)
			while true:
				mem[to] = mem[from]
				if mem[from] == 0:
					break
				to += 1
				from += 1
		"unload_resource":
			pass
		# the sound engine's runtime helpers (seg012, seg030); far calls, arguments at sp
		"compare_ds_ss":
			regs[0] = 1
		"timer_reg_callback":
			if timer_callbacks.size() < 5:
				timer_callbacks.append([_r16(regs[4]), _r16(regs[4] + 2)])
		"timer_remove_callback":
			timer_callbacks.erase([_r16(regs[4]), _r16(regs[4] + 2)])
		"add_exit_handler", "nopsub_3219D", "flush_stdin", "replay_unk2":
			pass
		"timer_copy_counter":  # timer_copy_unk = timer_callback_counter + the ticks given
			var count := _r16(_sym("timer_callback_counter")) | (_r16(_sym("timer_callback_counter") + 2) << 16)
			var until := (count + (_r16(regs[4]) | (_r16(regs[4] + 2) << 16))) & 0xFFFFFFFF
			_w16(_sym("timer_copy_unk"), until & 0xFFFF)
			_w16(_sym("timer_copy_unk") + 2, until >> 16)
		"timer_wait_for_dx":  # until timer_callback_counter reaches timer_copy_unk (unsigned)
			var count := _r16(_sym("timer_callback_counter")) | (_r16(_sym("timer_callback_counter") + 2) << 16)
			var until := _r16(_sym("timer_copy_unk")) | (_r16(_sym("timer_copy_unk") + 2) << 16)
			if timer_waits and count < until:
				_blocked = true
				pc -= 1  # the call again when it goes on
		"far ptr fatal_error":
			push_error("original fatal_error: " + _string(_r16(regs[4])))
			pc = END
		"toupper":
			var ch := _r16(regs[4]) & 0xFF
			regs[0] = ch - 32 if ch >= 0x61 and ch <= 0x7A else ch
		"audio_make_filename":
			regs[0] = _make_filename(_string(_r16(regs[4])), _string(_r16(regs[4] + 2)), _string(_r16(regs[4] + 4)))
		"file_load_binary_nofatal":
			var loaded := _load_file(_string(_r16(regs[4])), false)
			regs[0] = 0
			regs[2] = loaded
		"file_decomp_nofatal":
			var unpacked := _load_file(_string(_r16(regs[4])), true)
			regs[0] = 0
			regs[2] = unpacked
		"locate_shape_fatal", "locate_shape_nofatal":
			var res := _r16(regs[4]) + (_r16(regs[4] + 2) << 4)
			var chunk := _locate_chunk(res, _string(_r16(regs[4] + 4)))
			if chunk < 0 and target[1] == "locate_shape_fatal":
				push_error("original locate_shape_fatal: no " + _string(_r16(regs[4] + 4)))
				pc = END  # as bto_core, whose first error ends the routine
			regs[0] = maxi(chunk, 0) & 0xF
			regs[2] = maxi(chunk, 0) >> 4
		"camera_done":
			camera_bp = regs[5]  # the frame of update_frame_camera, kept for reading its locals
		_:
			push_error("unknown native " + str(target[1]))
			pc = END
	# called as `push cs; call near ptr`: the routine's retf would take that word off the stack
	if target[1] in ["update_crash_state", "state_op_unk", "replay_unk2"]:
		_pop()


## A zero-terminated string in the data segment.
func _string(at: int) -> String:
	var bytes := PackedByteArray()
	while mem[at] != 0 and bytes.size() < 256:
		bytes.append(mem[at])
		at += 1
	return bytes.get_string_from_ascii()


## audio_make_filename (seg030): the name's directory, the prefix, the name's own part, a dot and the
## extension, in audio_filetemp.
func _make_filename(name: String, ext: String, prefix: String) -> int:
	var cut := name.rfind("\\") + 1
	var text := name.substr(0, cut) + prefix + name.substr(cut) + "." + ext
	var at := _sym("audio_filetemp")
	for i in text.length():
		mem[at + i] = text.unicode_at(i)
	mem[at + text.length()] = 0
	return at


## file_load_binary_nofatal / file_decomp_nofatal: a file of the game folder at a new heap segment
## (unpacked for decomp); returns the segment, 0 if the file is missing.
func _load_file(name: String, packed: bool) -> int:
	if not file_loader.is_valid():
		return 0
	var bytes: PackedByteArray = file_loader.call(name)
	if bytes.is_empty():
		return 0
	if packed:
		bytes = Pack.unpack(bytes)
	var segment := _heap
	if name.to_upper().ends_with(".DRV"):
		segment = DRIVER_SEG  # the sound driver's code is translated for this segment
	elif (segment << 4) + bytes.size() > mem.size():
		push_error("sound memory full")
		pc = END  # as bto_core, whose first error ends the routine
		return 0
	for i in bytes.size():
		mem[(segment << 4) + i] = bytes[i]
	if segment == _heap:
		_heap += (bytes.size() + 15) >> 4
	return segment


## locate_shape (seg012) in the resource archive at linear address `res`: the linear address of chunk
## `name`'s data, or -1.
func _locate_chunk(res: int, name: String) -> int:
	var count := _r16(res + 4)
	for i in count:
		var id := PackedByteArray([mem[res + 6 + i * 4], mem[res + 7 + i * 4], mem[res + 8 + i * 4], mem[res + 9 + i * 4]]).get_string_from_ascii()
		if id == name.substr(0, 4):
			return res + 6 + count * 8 + (_r16(res + 6 + count * 4 + i * 4) | (_r16(res + 8 + count * 4 + i * 4) << 16))
	return -1


## Gives this interpreter the memory the sound engine needs (driver, loaded files) above the far segment.
##
## Godot's read-only (const) arrays and dictionaries are not safe to index from two threads at once:
## the sound's interpreter runs on its own thread, so it gets writable copies of the program and
## tables.
func enable_sound(driver_name := "ad15") -> void:
	mem.resize(SOUND_MEMORY)
	program = BtoData.PROGRAM.duplicate(true)
	tables = BtoData.TABLES.duplicate(true)
	driver = BtoData.DRIVERS[driver_name].duplicate()


## Runs a translated routine through a far pointer from the sound engine's memory with word arguments
## (the timer callbacks, the driver).
func call_far_proc(offset: int, segment: int, args: Array) -> void:
	regs = [0, 0, 0, 0, 0, 0, 0, 0]
	es = 0
	ds = 0
	ss = 0
	cs = CODE_SEG
	# below a waiting routine's stack, as the interrupt runs on the stack it finds
	regs[4] = ((_paused[0][4] - 0x40) & 0xFFFF) if waiting else STACK_TOP
	for i in range(args.size() - 1, -1, -1):
		_push(args[i])
	_w16(ARGS + 0xF0, offset)
	_w16(ARGS + 0xF2, segment)
	pc = END
	_call_far(ARGS + 0xF0)
	_run()


## update_crash_state calls of the last translated update_player_state, opponent_op or player_op tail
## run: the kind and MplayerFlag of each.
var crash_calls: Array[int] = []
var crash_flags: Array[int] = []


## sub_18D60 for the opponent (opponent_op, init_game_state): the guide point `step` of path piece
## trackdata3[index] (the opponent's route) with the points beside it (car_vec_unk4 and 5, at +6 and
## +0Ch of its output) and field_B6 (+12h), and the target speed it writes to state.field_3F9 from
## oppnentSped. Returns {"done": al, "point", "left", "right", "b6", "speed"}.
func opponent_point(index: int, step: int) -> Dictionary:
	var out := ARGS + 0x60
	_start("sub_18D60", [_r16(_far["trackdata3"] + index * 2), out, step & 0xFF, _sym("state.field_3F9")])
	return {"done": regs[0] & 0xFF, "point": _vec(out), "left": _vec(out + 6), "right": _vec(out + 0xC),
			"b6": _r16s(out + 0x12), "speed": mem[_sym("state.field_3F9")]}


## trackdata3 entry `index` (the opponent's route: path pieces, 0 after the last).
func route_piece(index: int) -> int:
	return far_s16("trackdata3", index * 2)


func _vec(at: int) -> Vector3i:
	return Vector3i(_r16s(at), _r16s(at + 2), _r16s(at + 4))


## The original's opponent_op (seg001.asm) on the state in the data segment (test_opponent_diff.gd).
func run_opponent_op() -> void:
	crash_calls.clear()
	crash_flags.clear()
	_start("opponent_op", [])


## setup_aero_trackdata (seg001.asm) on a car's `simd` chunk: copies it to simd_player (simd_opponent
## for `opponent`) and returns the air resistance table it builds in td04_aerotable_pl (td05_aerotable_op),
## 64 words.
func aero_table(simd: PackedByteArray, opponent: bool) -> PackedInt32Array:
	_touch()
	var at := FAR_LINEAR + OPPONENT_OFFSET
	for i in 0x800:
		mem[at + i] = 0
	for i in mini(simd.size(), 0x400):
		mem[at + 0x300 + i] = simd[i]
	_start("setup_aero_trackdata", [OPPONENT_OFFSET, FAR_SEGMENT, 1 if opponent else 0])
	var table: int = _far["td05_aerotable_op" if opponent else "td04_aerotable_pl"]
	var out := PackedInt32Array()
	for i in 64:
		out.append(_r16s(table + i * 2))
	return out


## load_opponent_data (seg004.asm) for driver `type` (game_opponenttype, 1 for OPP1.PRE) with its
## chunks `sped`, `path` and the `nam` text: copies the speeds to oppnentSped and the name to
## unk_46464, and writes the opponent's route (the path pieces where it branches, ending in 0, 1)
## to trackdata3. Needs track_setup to have run.
## `memory`: the whole resource as the original holds it (OpponentData.memory), with `sped_at` and
## `path_at` its chunks' offsets: sped[element] then reads on past the chunk as the original does.
func load_opponent(type: int, sped: PackedByteArray, path: PackedByteArray, nam: PackedByteArray, memory := PackedByteArray(), sped_at := -1, path_at := -1) -> void:
	_touch()
	var at := FAR_LINEAR + OPPONENT_OFFSET
	for i in 0x300:
		mem[at + i] = 0
	_opp_chunks = {"sped": 0, "path": 0x100, "simd": 0x300}
	if not memory.is_empty() and sped_at >= 0 and path_at >= 0 and OPPONENT_MEMORY + memory.size() < 0x3FFE:
		for i in memory.size():
			mem[at + OPPONENT_MEMORY + i] = memory[i]
		_opp_chunks["sped"] = OPPONENT_MEMORY + sped_at
		_opp_chunks["path"] = OPPONENT_MEMORY + path_at
	for i in mini(sped.size(), 0x100):
		mem[at + i] = sped[i]
	for i in mini(path.size(), 0x100):
		mem[at + 0x100 + i] = path[i]
	for i in mini(nam.size(), 0xFF):
		mem[at + 0x200 + i] = nam[i]
	mem[_sym("gameconfig.game_opponenttype")] = type
	_start("load_opponent_data", [])


## The original's update_player_state for the player (state.playerstate, simd_player), with the
## opponent (state.opponentstate, simd_opponent) when gameconfig.game_opponenttype is set.
func run_player_tick() -> void:
	crash_calls.clear()
	crash_flags.clear()
	_start("update_player_state", [_sym("state.playerstate"), _sym("simd_player"), _sym("state.opponentstate"), _sym("simd_opponent"), 0])


## Planes of GAME.PRE for the plane routines (set by TrackMap).
var planes: Array = []


## plane_origin_op (seg001.asm): height above plane `index` at (x, y, z), along its normal.
func _plane_origin(index: int, x: int, y: int, z: int) -> int:
	return TrackMap.plane_origin_op(planes[index], index, get_var("terrainHeight"), get_var("elem_xCenter"), get_var("elem_zCenter"), x, y, z)


## plane_rotate_op for a vector on the Y axis with no extra rotation (all the camera needs): the
## plane's matrix times vec_unk2 into vec_planerotopresult.
func _plane_rotate() -> void:
	var at := _sym("vec_unk2")
	var v := Vector3i(_r16s(at), _r16s(at + 2), _r16s(at + 4))
	var index := get_var("planindex_copy")
	var out := v
	if index >= 0 and index < planes.size():
		out = Mat14.mul_vector(v, planes[index].matrix)
	var result := _sym("vec_planerotopresult")
	_w16(result, out.x)
	_w16(result + 2, out.y)
	_w16(result + 4, out.z)


static func multiply_and_scale(a: int, b: int) -> int:
	var mul := a * b * 4
	return (mul >> 16) + ((mul & 0x8000) >> 15)


static func cos_fast(angle: int) -> int:
	return sin_fast(angle + 0x100)


static func sin_fast(angle: int) -> int:
	var s := angle & 0xFFFF
	var c := s & 0xFF
	match (s >> 8) & 3:
		0:
			return _sintab[c]
		1:
			return _sintab[0x100 - c]
		2:
			return -_sintab[c]
	return -_sintab[0x100 - c]


static var _atan_table := PackedByteArray()
static var _sintab := PackedInt32Array(SINTAB)  # packed: safe to read from the sound's thread too


## polarAngle's atantable from the data segment image `image`.
static func _load_atan_table(image: PackedByteArray) -> void:
	var at: int = BtoData.SYMBOLS["atantable"]
	_atan_table = image.slice(at, at + 257)


## polarAngle (seg012.asm): the original's table lookup (atantable) with its octant
## fix-ups. Arguments in the original's order (first = x or z, second = the other axis).
static func polar_angle(z: int, y: int) -> int:
	if _atan_table.is_empty():
		_load_atan_table(Marshalls.base64_to_raw(BtoData.IMAGE))
	var flags := 0
	var a := z
	var b := y
	if a < 0:
		flags |= 8
		a = -a
	if b < 0:
		flags |= 4
		b = -b
	var result := 0x80
	if a == b:
		if a == 0:
			return 0
	else:
		if a > b:
			var t := a
			a = b
			b = t
			flags |= 2
		var q := (a << 16) / b
		result = _atan_table[(q >> 8) + (1 if (q & 0xFF) >= 0x80 else 0)]
	match flags:
		0: return result
		2: return -result + 0x100
		4: return -result + 0x200
		6: return result + 0x100
		8: return -result
		10: return result - 0x100
		12: return result - 0x200
	return -(result + 0x100)


## polarRadius2D (seg012.asm).
static func polar_radius(z: int, y: int) -> int:
	var r := absi(polar_angle(z, y))
	if r >= 0x100:
		r = 0x200 - r
	if r <= 0x80:
		return (absi(y) << 14) / cos_fast(r)
	return (absi(z) << 14) / sin_fast(r)


# --- operands -----------------------------------------------------------------

func _ea(o: Array) -> int:
	var a: int = o[3]
	if o[1] >= 0:
		a += regs[o[1]]
	if o[2] >= 0:
		a += regs[o[2]]
	a &= 0xFFFF
	match o[4]:
		0:  # ds, or ss through bp (both 0 outside the sound engine)
			a += (ss if o[1] == 5 or o[2] == 5 else ds) << 4
		1:
			a += es << 4
		2:
			a += cs << 4
		3:
			a += ss << 4
	return a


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
			match r:
				16:
					return es
				17:
					return cs
				18:
					return ds
				19:
					return ss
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
			elif r == 16:
				es = value & 0xFFFF
			elif r == 18:
				ds = value & 0xFFFF
			elif r == 19:
				ss = value & 0xFFFF
			return
	var a := _ea(o)
	if bits == 8:
		mem[a] = value & 0xFF
	else:
		_w16(a, value)


func _r16(a: int) -> int:
	return mem[a] | (mem[a + 1] << 8)


func _r16s(a: int) -> int:
	return _to_signed(_r16(a), 16)


func _r32s(a: int) -> int:
	return _to_signed(_r16(a) | (_r16(a + 2) << 16), 32)


func _w16(a: int, v: int) -> void:
	mem[a] = v & 0xFF
	mem[a + 1] = (v >> 8) & 0xFF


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


## player_op after update_player_state (seg001.asm, `mov al, state.field_45B` to the end): the
## path piece, guide point, wrong way and penalty state; update_crash_state calls land in crash_calls.
func run_player_op_tail() -> void:
	crash_calls.clear()
	_start("player_op_tail", [0])


## The original's sub_2298C (seg005.asm): moves state.game_vec1 and picks field_3F7.
func run_camera_follow() -> void:
	_start("sub_2298C", [])


## The camera part of update_frame (seg003.asm, `cmp followOpponentFlag, 0` to loc_1A4D6) for
## camera mode `mode`; returns the camera position and the heading and pitch angles it works out.
func run_camera_pose(mode: int) -> Dictionary:
	_touch()
	mem[_sym("cameramode")] = mode
	_start("update_frame_camera", [])
	# the prologue pushed bp (sp - 2 at entry) and set bp = sp: locals are at bp + offset
	var bp := camera_bp
	return {"pos": Vector3i(_r16s(bp - 88), _r16s(bp - 86), _r16s(bp - 84)), "heading": _r16s(bp - 92), "pitch": _r16s(bp - 250)}
