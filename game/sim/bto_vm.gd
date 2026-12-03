class_name BtoVm
extends RefCounted
## The asm tools/gen_bto.py translated into BtoData, its helpers in GDScript.
## An attached NativeTrack runs NATIVE_ROUTINES; read `mem` after sync().

const END := 0xFFFF
const STACK_TOP := 0xFE00
## Free space above the data segment for vectors passed to the routines.
const ARGS := 0xF000
# Scratch words in the ARGS page for the routine calls below.
const PENALTY_ARGS := ARGS + 0x40
const GUIDE_OUT := ARGS + 0x50
const OPPONENT_OUT := ARGS + 0x60
const POINTS_OUT := ARGS + 0x80
const SONG_NAMES := ARGS + 0x80  # the sound VM's own: three file names, 0x10 bytes each
const POINTS_SPEED := ARGS + 0xA0
const FAR_TARGET := ARGS + 0xF0  # far calls: the sound VM's callbacks and driver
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
const TCOMP_OFFSET := 0x6C00  # track_setup's "tcomp" block, 0x380 bytes
const WALLS_OFFSET := 0x7000
const PLANES_OFFSET := 0x7600  # GAME.PRE's `plan` chunk, 0x22 bytes per plane (planptr)
## OPPn.PRE's `sped` here, `path` +100h, `nam` +200h; a car's `simd` +300h (for
## setup_aero_trackdata). The planes end at 0xBD30, below it.
const OPPONENT_OFFSET := 0xC000
## The whole segment: detect_penalty's td01_track_file_cpy[-1] wraps to 0xFFFE
## (LegacyLayout.penalty_route_word).
const FAR_SIZE := 0x10000
## load_opponent's whole resource, from OPPONENT_OFFSET.
const OPPONENT_MEMORY := 0x800
const PENALTY_ALIAS := FAR_LINEAR + LegacyLayout.ALIAS_OFFSET
## load_opponent's room from OPPONENT_OFFSET, below the wrapped td01[-1] word.
const OPPONENT_ROOM := PENALTY_ALIAS - FAR_LINEAR - OPPONENT_OFFSET
## Chunk offsets from OPPONENT_OFFSET, and the `simd` size.
const OPP_SPED := 0
const OPP_PATH := 0x100
const OPP_NAM := 0x200
const OPP_SIMD := 0x300
const OPP_EMPTY := 0x700
const OPP_SIMD_SIZE := 0x400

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

## Every translated routine's segment: a far pointer CODE_SEG:pc calls it.
const CODE_SEG := 0xC0DE
## Where the .DRV is loaded: DRIVER_SEG:offset calls its code at that offset.
const DRIVER_SEG := 0x2000
## file_load_binary_nofatal's files, each at a segment of its own.
const HEAP_SEG := 0x2200
const SOUND_MEMORY := 0x60000
## Stack words an interrupt leaves free below a waiting routine's stack.
const INTERRUPT_GAP := 0x40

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
var _opp_chunks := {"sped": OPP_SPED, "path": OPP_PATH, "simd": OPP_SIMD}  # from OPPONENT_OFFSET
var es := 0
var ds := 0
var ss := 0
var cs := CODE_SEG
## port_in(port) -> byte, port_out(port, byte); unset, reads give 0.
var port_in := Callable()
var port_out := Callable()
## timer_reg_callback's [offset, segment] far pointers.
var timer_callbacks: Array = []
## On, a timer_wait_for_dx not yet due pauses (`waiting`); timer_tick runs the
## callbacks below its stack, then resumes it. Off, waits pass at once.
var timer_waits := false
var waiting := false
## The sound driver's step cap per routine: well above
## the longest valid one (AdLib 207 thousand, MT-32 fade-out 6.8 million).
const SOUND_STEP_CAPS := {"ad15": 1000000, "mt15": 20000000}
## The sound driver: a routine at the step cap or a fault stops it for good.
var stop_on_cap := false
var stopped := false
## The last file the sound code loaded, named when it faults.
var last_file := ""
var _faulted := false
## A routine's step cap; the track code's, and the sound driver's below.
var max_steps := 50000000
var _blocked := false
var _paused := []
## file_load_binary_nofatal's loader: name -> bytes, empty if missing.
var file_loader := Callable()
var _heap := HEAP_SEG
var _far := {}  # trakdata table name -> linear address
var _far_size := {}  # each trakdata table's size in TRAKDATA
var camera_bp := 0
## BtoData's, or a few instructions from game/tools/test_vm.gd.
var program: Array = BtoData.PROGRAM
## Jump tables and driver offsets -> pcs (copies after enable_sound).
var tables: Dictionary = BtoData.TABLES
var driver: Dictionary = BtoData.DRIVERS["ad15"]
## NativeTrack runs NATIVE_ROUTINES on a copy of `mem`, refreshed when stale;
## sync() brings its writes back before anything reads `mem`.
var native_track: Object = null
var _native_stale := true
var _native_writes := false
## The routines NativeTrack runs. They and every routine they call use only
## the natives that native/src/bto_core.cpp has.
const NATIVE_ROUTINES := ["track_setup", "build_track_object", "detect_penalty", "sub_18D60", "bto_auxiliary1", "subst_hillroad_track"]
static var _native_entries := {}  # NATIVE_ROUTINES' pcs
static var _probe_spec := PackedInt32Array()
static var _build_track_object: int = BtoData.ENTRY["build_track_object"]
static var _POS_LX: int = BtoData.SYMBOLS["state.playerstate.car_posWorld1.lx"]
static var _POS_LZ: int = BtoData.SYMBOLS["state.playerstate.car_posWorld1.lz"]
var _probe_at := PackedInt32Array([0, 0, 0, 0, 0, 0])  # pos and prev
## probe_track_object's results: [variable, unsigned byte (else signed word)].
const PROBE_RESULTS := [
	["current_surf_type", true], ["planindex", false], ["wallindex", false], ["wallHeight", false],
	["elRdWallRelated", false], ["terrainHeight", false], ["elem_xCenter", false], ["elem_zCenter", false],
	["byte_4392C", true], ["wallOrientation", false], ["wallStartX", false], ["wallStartZ", false],
]


func _init() -> void:
	mem = Marshalls.base64_to_raw(BtoData.IMAGE)
	if _atan_table.is_empty():  # not on first use: the sound runs on another thread
		_load_atan_table(mem)
	mem.resize(FAR_LINEAR + FAR_SIZE)
	var offset := 0
	for entry in TRAKDATA:
		_far[entry[0]] = FAR_LINEAR + offset
		_far_size[entry[0]] = entry[1]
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


## detect_penalty's td01_track_file_cpy[-1] (LegacyLayout.penalty_route_word).
func set_penalty_route_word(word: int) -> void:
	_store16(PENALTY_ALIAS, word)


## NATIVE_ROUTINES in NativeTrack from now on, if the library is there.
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
	if _native_entries.is_empty():
		for name in NATIVE_ROUTINES:
			_native_entries[BtoData.ENTRY[name]] = true
	native_track.set_results(_probe_spec)
	_native_stale = false
	return true


## Puts the bytes NativeTrack wrote since the last sync into `mem`.
func sync() -> void:
	if _native_writes:
		mem = native_track.merge_writes(mem)
		_native_writes = false


## Before `mem` is written: NativeTrack's copy is stale from now on.
func _touch() -> void:
	if _native_writes:
		sync()
	_native_stale = true


## NativeTrack's copy is current, so BtoVm reads and writes it, not `mem`.
func _native_holds() -> bool:
	return native_track != null and not _native_stale


## Before a routine in NativeTrack, its copy takes `mem` when `mem` is newer.
func _native_take() -> void:
	if _native_stale:
		native_track.set_memory(mem)
		_native_stale = false


# The loads and stores test _native_holds() themselves, since they run often.
func _load8(at: int) -> int:
	return native_track.peek(at) if native_track != null and not _native_stale else mem[at]


func _load16(at: int) -> int:
	return native_track.r16(at) if native_track != null and not _native_stale else _r16(at)


func _load16s(at: int) -> int:
	var v := _load16(at)
	return v - 0x10000 if v >= 0x8000 else v


func _store8(at: int, value: int) -> void:
	if native_track != null and not _native_stale:
		native_track.poke(at, value & 0xFF)
		_native_writes = true
	else:
		mem[at] = value & 0xFF


func _store16(at: int, value: int) -> void:
	if native_track != null and not _native_stale:
		native_track.w16(at, value & 0xFFFF)
		_native_writes = true
	else:
		_w16(at, value)


## build_track_object for a wheel moving from `prev` to `pos` (TrackMap.probe3);
## returns PROBE_RESULTS' values.
func probe_track_object(pos: Vector3i, prev: Vector3i) -> PackedInt32Array:
	if native_track == null:
		build_track_object(pos, prev)
		var out := PackedInt32Array()
		for r in PROBE_RESULTS:
			out.append(mem[_sym(r[0])] if r[1] else _r16s(_sym(r[0])))
		return out
	if _native_stale:
		_native_take()
	_native_writes = true
	_probe_at[0] = pos.x
	_probe_at[1] = pos.y
	_probe_at[2] = pos.z
	_probe_at[3] = prev.x
	_probe_at[4] = prev.y
	_probe_at[5] = prev.z
	return native_track.build_track_object(_build_track_object, ARGS, _probe_at)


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
	var wall_room := (PLANES_OFFSET - WALLS_OFFSET) / 6
	if walls.size() > wall_room:
		push_warning("GAME.PRE has %d walls; only %d fit" % [walls.size(), wall_room])
	for i in mini(walls.size(), wall_room):
		var a := FAR_LINEAR + WALLS_OFFSET + i * 6
		_w16(a, walls[i].x)
		_w16(a + 2, walls[i].y)
		_w16(a + 4, walls[i].z)


## GAME.PRE's plane records where planptr points.
func load_planes(chunk: PackedByteArray) -> void:
	_touch()
	for i in mini(chunk.size(), OPPONENT_OFFSET - PLANES_OFFSET):
		mem[FAR_LINEAR + PLANES_OFFSET + i] = chunk[i]


## Runs the original's track_setup; returns its error code (0 = valid track).
func track_setup() -> int:
	_start("track_setup", [])
	return _to_signed(regs[0], 16)


## detect_penalty (seg001.asm) at car_posWorld1's lx, lz; "counter" -2: off map.
## It also updates state.game_startcol/2 and game_startrow/2.
func detect_penalty(lx: int, lz: int, piece: int) -> Dictionary:
	_store16(_POS_LX, lx)
	_store16(_POS_LX + 2, lx >> 16)
	_store16(_POS_LZ, lz)
	_store16(_POS_LZ + 2, lz >> 16)
	_store16(PENALTY_ARGS, piece)
	_store16(PENALTY_ARGS + 2, 0)
	_start("detect_penalty", [PENALTY_ARGS, PENALTY_ARGS + 2])
	return {"found": regs[0] & 0xFF, "piece": _load16s(PENALTY_ARGS), "counter": _load16s(PENALTY_ARGS + 2)}


## sub_18D60 for the player (car_vec_unk3); "word12" is +12h (field_B6). Its
## car_vec_unk4/5 are read only for the opponent, so not returned.
func guide_point(piece: int, step: int) -> Dictionary:
	_start("sub_18D60", [piece, GUIDE_OUT, step & 0xFF, 0])
	return {"done": regs[0] & 0xFF, "point": _vec(GUIDE_OUT), "word12": _load16s(GUIDE_OUT + 0x12)}


## Every sub_18D60 point of path piece `piece`, in step order; its vector and
## speed byte go to scratch words that no routine of the race reads.
func guide_points(piece: int) -> Array[Vector3i]:
	var out := POINTS_OUT
	var points: Array[Vector3i] = []
	for step in 256:
		_start("sub_18D60", [piece, out, step, POINTS_SPEED])
		points.append(_vec(out))
		if regs[0] & 0xFF != 0:
			break
	return points


## A word of td01_track_file_cpy or td02_penalty_related.
func path_link(table: String, piece: int) -> int:
	return far_s16(table, piece * 2)


## bto_auxiliary1: the solid objects on a tile, as world positions.
func auxiliary_objects(col: int, tile_south: int) -> Array[Vector3i]:
	_start("bto_auxiliary1", [col, tile_south, OBJECT_BUFFER])
	var result: Array[Vector3i] = []
	for i in _to_signed(regs[0], 16):
		result.append(_vec(OBJECT_BUFFER + i * 6))
	return result


func far_byte(table: String, index: int) -> int:
	return _load8(_far[table] + index)


## A trakdata table's bytes, its whole size in TRAKDATA.
func far_table(table: String) -> PackedByteArray:
	return read_bytes(_far[table], _far_size[table])


func far_s16(table: String, byte_offset: int) -> int:
	return _load16s(_far[table] + byte_offset)


func set_far_byte(table: String, index: int, value: int) -> void:
	_store8(_far[table] + index, value)


func set_far_word(table: String, byte_offset: int, value: int) -> void:
	_store16(_far[table] + byte_offset, value)


func build_track_object(pos: Vector3i, prev: Vector3i) -> void:
	var args := ARGS
	for i in 3:
		_store16(args + i * 2, pos[i])
		_store16(args + 6 + i * 2, prev[i])
	_start("build_track_object", [args, args + 6])


func substitute_hill_road(terrain: int, element: int) -> int:
	_start("subst_hillroad_track", [terrain, element])
	return regs[0] & 0xFFFF


func get_var(name: String) -> int:
	return _load16s(_sym(name))


func get_byte(name: String) -> int:
	return _load8(_sym(name))


func table_s16(name: String, index: int) -> int:
	return _load16s(_sym(name) + index * 2)


func set_var(name: String, value: int) -> void:
	_store16(_sym(name), value)


func set_dword(name: String, value: int) -> void:
	_store16(_sym(name), value)
	_store16(_sym(name) + 2, value >> 16)


func get_var_at(name: String, offset: int) -> int:
	return _load16s(_sym(name) + offset)


func set_var_at(name: String, offset: int, value: int) -> void:
	_store16(_sym(name) + offset, value)


## Writing `vm.mem[at]` from another object would copy the whole memory.
func poke(at: int, value: int) -> void:
	_store8(at, value)


## One pass over the memory, with no copy of the whole of it.
func write_bytes(at: int, bytes: PackedByteArray) -> void:
	if _native_holds():
		native_track.write_bytes(at, bytes)
		_native_writes = true
		return
	for i in bytes.size():
		mem[at + i] = bytes[i]


## `count` bytes from `at`, from whichever copy is current.
func read_bytes(at: int, count: int) -> PackedByteArray:
	return native_track.read_bytes(at, count) if _native_holds() else mem.slice(at, at + count)


func set_byte(name: String, value: int) -> void:
	_store8(_sym(name), value)


func _sym(name: String) -> int:
	return BtoData.SYMBOLS[name]


## Any translated routine, cdecl word arguments; the result is in `regs`.
func call_proc(entry: String, args: Array) -> void:
	_start(entry, args)


func _start(entry: String, args: Array) -> void:
	call_at(BtoData.ENTRY[entry], args)


## call_proc by program counter.
func call_at(entry: int, args: Array) -> void:
	if stopped:
		return
	if native_track != null and _native_entries.has(entry):
		_native_take()
		regs.assign(Array(native_track.call_proc(entry, PackedInt32Array(args))))
		_native_writes = true
		return
	_touch()
	if waiting:
		finish_waits()  # its stack is where this call's goes
	regs = [0, 0, 0, 0, 0, 0, 0, 0]
	es = 0
	ds = 0
	ss = 0
	cs = CODE_SEG
	regs[4] = STACK_TOP
	# cdecl: last argument pushed first
	for i in range(args.size() - 1, -1, -1):
		_push(args[i])
	_push(0)  # cs
	_push(END)
	pc = entry
	_run()
	_pause_if_blocked()


## timer_intr_callback: timer_callback_counter + 1, the callbacks, then the
## waiting routine goes on.
func timer_tick() -> void:
	if stopped:
		return
	var at: int = _sym("timer_callback_counter")
	var count := ((_r16(at) | (_r16(at + 2) << 16)) + 1) & 0xFFFFFFFF
	_w16(at, count & 0xFFFF)
	_w16(at + 2, count >> 16)
	for cb in timer_callbacks.duplicate():
		call_far_proc(cb[0], cb[1], [])
	if waiting:
		resume()


## Until the waiting routine returns or waits again.
func resume() -> void:
	if not waiting or stopped:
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


## The waiting routine runs to its end, its remaining waits passing at once.
func finish_waits() -> void:
	var on := timer_waits
	timer_waits = false
	resume()
	timer_waits = on


## Mute and key off every OPL voice, free every MIDI channel's notes, pedal
## included (as bto_core.cpp does).
func _silence_ports() -> void:
	if not port_out.is_valid():
		return
	for group in 3:
		for op in 6:
			var offset := group * 8 + op
			port_out.call(0x388, 0x40 + offset)
			port_out.call(0x389, 0x3F)
			port_out.call(0x388, 0x80 + offset)
			port_out.call(0x389, 0xFF)
	for reg in range(0xB0, 0xB9):
		port_out.call(0x388, reg)
		port_out.call(0x389, 0)
	port_out.call(0x388, 0xBD)
	port_out.call(0x389, 0)
	for ch in 16:
		for controller in [0x40, 0x7B, 0x78]:
			port_out.call(0x330, 0xB0 | ch)
			port_out.call(0x330, controller)
			port_out.call(0x330, 0)


func _stop_driver(why := "ran too long") -> void:
	stopped = true
	timer_callbacks.clear()
	waiting = false
	pc = END
	_silence_ports()
	push_warning("The sound driver %s and was stopped: no more sound." % why)


## A fault in the original's code: the sound driver stops for good (its file is
## named, once); any other routine reports an engine error.
func _fault(text: String) -> void:
	if stop_on_cap:
		if not stopped:
			var file := (" on " + last_file) if last_file != "" else ""
			_stop_driver("failed (%s)%s" % [text, file])
		_faulted = true
		return
	if not _faulted:
		push_error(text)
	_faulted = true
	pc = END


func _rb(a: int) -> int:
	if a < 0 or a >= mem.size():
		_fault("memory access out of range: %d" % a)
		return 0
	return mem[a]


func _wb(a: int, v: int) -> void:
	if a < 0 or a >= mem.size():
		_fault("memory access out of range: %d" % a)
		return
	mem[a] = v


func _pause_if_blocked() -> void:
	if not _blocked:
		return
	_blocked = false
	waiting = true
	_paused = [regs.duplicate(), zf, sf, of, cf, pc, es, ds, ss, cs]


func _run() -> void:
	var guard := 0
	_faulted = false
	while pc != END and not _blocked and not _faulted:
		guard += 1
		if guard > max_steps:
			if stop_on_cap:
				_stop_driver()
			else:
				push_error("original routine did not finish")
			return
		var ins: Array = program[pc]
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
					_fault("driver call to an offset not translated")
			LDS:
				var lds_at := _ea(ins[3])
				_wr(ins[2], 16, _r16(lds_at))
				ds = _r16(lds_at + 2)
			MOVSB:
				_wb(regs[7] + (es << 4), _rb(regs[6] + (ds << 4)))
				regs[6] = (regs[6] + 1) & 0xFFFF
				regs[7] = (regs[7] + 1) & 0xFFFF
			REPNESCASB:  # until cx runs out or al matches es:[di]
				while regs[1] != 0:
					regs[1] = (regs[1] - 1) & 0xFFFF
					var scanned := _rb(regs[7] + (es << 4))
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
						_fault("division by zero in original routine")
						return
					var ax := regs[0]
					regs[0] = ((ax / divisor8) & 0xFF) | ((ax % divisor8) << 8)
					continue
				var dividend := regs[0] | (regs[2] << 16)
				var divisor := _rd(ins[2], 16)
				if divisor == 0:
					_fault("division by zero in original routine")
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
					_wb(regs[7] + (es << 4), _rb(regs[6] + (ds << 4)))
					regs[6] = (regs[6] + 1) & 0xFFFF
					regs[7] = (regs[7] + 1) & 0xFFFF
					regs[1] = (regs[1] - 1) & 0xFFFF
			LOOP:
				regs[1] = (regs[1] - 1) & 0xFFFF
				if regs[1] != 0:
					pc = ins[2][1]
			NOP:
				pass
			REPMOVSW:  # rep movsw: cx words
				while regs[1] != 0:
					_w16(regs[7] + (es << 4), _r16(regs[6] + (ds << 4)))
					regs[6] = (regs[6] + 2) & 0xFFFF
					regs[7] = (regs[7] + 2) & 0xFFFF
					regs[1] = (regs[1] - 1) & 0xFFFF
			IDIV:
				var dividend := _to_signed(regs[0] | (regs[2] << 16), 32)
				var divisor := _to_signed(_rd(ins[2], 16), 16)
				if divisor == 0:
					_fault("division by zero in original routine")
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
				_fault("unsupported opcode %d" % op)
				return


func _jump(target: Array) -> void:
	if target[0] == 3:
		pc = target[1]
	else:  # table, indexed by bx unless another register is given
		var table: Array = tables[target[1]]
		var index: int = regs[target[2] if target.size() > 2 else 3] >> 1
		if index >= table.size():
			_fault("jump table index out of range")
			return
		pc = table[index]


## A far call through the pointer at `at`, to CODE_SEG or DRIVER_SEG.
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
		_fault("far call to %04X:%04X" % [segment, offset])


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
			if _r16(regs[4]) != 0 or _r16(regs[4] + 2) != 0:  # (0, 0) leaves AX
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
		# called as `push cs; call near ptr`: arguments start one word up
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
			var vin := Vector3i(_r16s(v_at), _r16s(v_at + 2), _r16s(v_at + 4))
			regs[0] = Mat14.mul_vector_ax(vin, m)
		"plane_origin_op":
			regs[0] = _plane_origin(_r16s(regs[4]), _r16s(regs[4] + 2), _r16s(regs[4] + 4), _r16s(regs[4] + 6)) & 0xFFFF
		"plane_rotate_op":
			_plane_rotate()
		# load_opponent_data's resource calls (far: arguments at sp)
		"file_load_resfile":
			regs[0] = OPPONENT_OFFSET
			regs[2] = FAR_SEGMENT
		"locate_text_res":
			regs[0] = OPPONENT_OFFSET + OPP_NAM
			regs[2] = FAR_SEGMENT
		"locate_shape_alt":
			# anything else (the car names "gnam", "gsna"): an empty string at +700h
			var name_at := _r16(regs[4] + 4)
			var chunk := PackedByteArray([mem[name_at], mem[name_at + 1], mem[name_at + 2], mem[name_at + 3]]).get_string_from_ascii()
			regs[0] = OPPONENT_OFFSET + _opp_chunks.get(chunk, OPP_EMPTY)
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
		# the sound engine's helpers (seg012, seg030); far: arguments at sp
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
			_fault("original fatal_error: " + _string(_r16(regs[4])))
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
				_fault("original locate_shape_fatal: no " + _string(_r16(regs[4] + 4)))
			regs[0] = maxi(chunk, 0) & 0xF
			regs[2] = maxi(chunk, 0) >> 4
		"camera_done":
			camera_bp = regs[5]  # update_frame_camera's frame, to read its locals
		_:
			_fault("unknown native " + str(target[1]))
	# called as `push cs; call near ptr`: their retf would pop that word
	if target[1] in ["update_crash_state", "state_op_unk", "replay_unk2"]:
		_pop()


## A zero-terminated string in the data segment.
func _string(at: int) -> String:
	var bytes := PackedByteArray()
	while _rb(at) != 0 and bytes.size() < 256:
		bytes.append(mem[at])
		at += 1
	return bytes.get_string_from_ascii()


## audio_make_filename (seg030): dir, prefix, name, ".", ext in audio_filetemp.
func _make_filename(name: String, ext: String, prefix: String) -> int:
	var cut := name.rfind("\\") + 1
	var text := name.substr(0, cut) + prefix + name.substr(cut) + "." + ext
	var at := _sym("audio_filetemp")
	for i in text.length():
		mem[at + i] = text.unicode_at(i)
	mem[at + text.length()] = 0
	return at


## file_load_binary_nofatal / file_decomp_nofatal: the file's new heap segment,
## or 0 when missing or memory is full.
func _load_file(name: String, packed: bool) -> int:
	if not file_loader.is_valid():
		return 0
	var bytes: PackedByteArray = file_loader.call(name)
	if packed and not bytes.is_empty():
		bytes = Pack.unpack(bytes)
	if bytes.is_empty():
		return 0
	last_file = name
	var segment := _heap
	if name.to_upper().ends_with(".DRV"):
		segment = DRIVER_SEG  # its code is translated for this segment
	elif (segment << 4) + bytes.size() > mem.size():
		_fault("sound memory full")
		return 0
	for i in bytes.size():
		mem[(segment << 4) + i] = bytes[i]
	if segment == _heap:
		_heap += (bytes.size() + 15) >> 4
	return segment


## locate_shape (seg012) on the archive at linear `res`: chunk `name`'s linear
## address, or -1.
func _locate_chunk(res: int, name: String) -> int:
	var count := _r16(res + 4)
	for i in count:
		var id := PackedByteArray([mem[res + 6 + i * 4], mem[res + 7 + i * 4], mem[res + 8 + i * 4], mem[res + 9 + i * 4]]).get_string_from_ascii()
		if id == name.substr(0, 4):
			return res + 6 + count * 8 + (_r16(res + 6 + count * 4 + i * 4) | (_r16(res + 8 + count * 4 + i * 4) << 16))
	return -1


## Sound memory above the far segment; the program and tables are copied, as
## Godot's const containers are not safe to index from two threads.
func enable_sound(driver_name := "ad15") -> void:
	mem.resize(SOUND_MEMORY)
	stop_on_cap = true
	max_steps = SOUND_STEP_CAPS.get(driver_name, SOUND_STEP_CAPS["ad15"])
	program = BtoData.PROGRAM.duplicate(true)
	tables = BtoData.TABLES.duplicate(true)
	driver = BtoData.DRIVERS[driver_name].duplicate()


## For the timer callbacks and the driver.
func call_far_proc(offset: int, segment: int, args: Array) -> void:
	if stopped:
		return
	regs = [0, 0, 0, 0, 0, 0, 0, 0]
	es = 0
	ds = 0
	ss = 0
	cs = CODE_SEG
	# below a waiting routine's stack, as the interrupt runs on the stack it finds
	regs[4] = ((_paused[0][4] - INTERRUPT_GAP) & 0xFFFF) if waiting else STACK_TOP
	for i in range(args.size() - 1, -1, -1):
		_push(args[i])
	_w16(FAR_TARGET, offset)
	_w16(FAR_TARGET + 2, segment)
	pc = END
	_call_far(FAR_TARGET)
	_run()


## update_crash_state calls in the last update_player_state, opponent_op or
## player_op tail: each one's kind and MplayerFlag.
var crash_calls: Array[int] = []
var crash_flags: Array[int] = []


## sub_18D60 for the opponent on trackdata3[index]: "left", "right" are
## car_vec_unk4/5, "speed" the oppnentSped it writes to state.field_3F9.
func opponent_point(index: int, step: int) -> Dictionary:
	var out := OPPONENT_OUT
	_start("sub_18D60", [_load16(_far["trackdata3"] + index * 2), out, step & 0xFF, _sym("state.field_3F9")])
	return {"done": regs[0] & 0xFF, "point": _vec(out), "left": _vec(out + 6), "right": _vec(out + 0xC),
			"b6": _load16s(out + 0x12), "speed": _load8(_sym("state.field_3F9"))}


## The opponent's route: path pieces, 0 after the last.
func route_piece(index: int) -> int:
	return far_s16("trackdata3", index * 2)


func _vec(at: int) -> Vector3i:
	return Vector3i(_load16s(at), _load16s(at + 2), _load16s(at + 4))


## opponent_op (seg001.asm), for test_opponent_diff.gd.
func run_opponent_op() -> void:
	crash_calls.clear()
	crash_flags.clear()
	_start("opponent_op", [])


## setup_aero_trackdata (seg001.asm): the 64-word air resistance table it builds
## in td04_aerotable_pl (td05_aerotable_op for `opponent`).
func aero_table(simd: PackedByteArray, opponent: bool) -> PackedInt32Array:
	_touch()
	var at := FAR_LINEAR + OPPONENT_OFFSET
	for i in OPPONENT_MEMORY:
		mem[at + i] = 0
	for i in mini(simd.size(), OPP_SIMD_SIZE):
		mem[at + OPP_SIMD + i] = simd[i]
	_start("setup_aero_trackdata", [OPPONENT_OFFSET, FAR_SEGMENT, 1 if opponent else 0])
	var table: int = _far["td05_aerotable_op" if opponent else "td04_aerotable_pl"]
	var out := PackedInt32Array()
	for i in 64:
		out.append(_r16s(table + i * 2))
	return out


## load_opponent_data (seg004.asm), after track_setup. With OpponentData.memory,
## sped[element] reads past its chunk as the original does.
func load_opponent(type: int, sped: PackedByteArray, path: PackedByteArray, nam: PackedByteArray, memory := PackedByteArray(), sped_at := -1, path_at := -1) -> void:
	_touch()
	var at := FAR_LINEAR + OPPONENT_OFFSET
	for i in OPP_SIMD:
		mem[at + i] = 0
	_opp_chunks = {"sped": OPP_SPED, "path": OPP_PATH, "simd": OPP_SIMD}
	if not memory.is_empty() and sped_at >= 0 and path_at >= 0 and OPPONENT_MEMORY + memory.size() < OPPONENT_ROOM:
		for i in memory.size():
			mem[at + OPPONENT_MEMORY + i] = memory[i]
		_opp_chunks["sped"] = OPPONENT_MEMORY + sped_at
		_opp_chunks["path"] = OPPONENT_MEMORY + path_at
	for i in mini(sped.size(), OPP_PATH - OPP_SPED):
		mem[at + OPP_SPED + i] = sped[i]
	for i in mini(path.size(), 0x100):
		mem[at + OPP_PATH + i] = path[i]
	for i in mini(nam.size(), 0xFF):
		mem[at + OPP_NAM + i] = nam[i]
	mem[_sym("gameconfig.game_opponenttype")] = type
	_start("load_opponent_data", [])


## update_player_state; the opponent too when game_opponenttype is set.
func run_player_tick() -> void:
	crash_calls.clear()
	crash_flags.clear()
	_start("update_player_state", [_sym("state.playerstate"), _sym("simd_player"), _sym("state.opponentstate"), _sym("simd_opponent"), 0])


## GAME.PRE's planes, set by TrackMap.
var planes: Array = []


## plane_origin_op (seg001.asm): height above plane `index` along its normal.
func _plane_origin(index: int, x: int, y: int, z: int) -> int:
	return TrackMap.plane_origin_op(planes[index], index, get_var("terrainHeight"), get_var("elem_xCenter"), get_var("elem_zCenter"), x, y, z)


## plane_rotate_op with no extra rotation (all the camera needs): the plane's
## matrix times vec_unk2 into vec_planerotopresult.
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
	return _sin_turn[(angle + 0x100) & 0x3FF]


static func sin_fast(angle: int) -> int:
	return _sin_turn[angle & 0x3FF]


## sin_fast's quarter table, unfolded to a whole turn of 1024 entries.
static func _whole_turn() -> PackedInt32Array:
	var out := PackedInt32Array()
	out.resize(0x400)
	for angle in 0x400:
		var c := angle & 0xFF
		match angle >> 8:
			0:
				out[angle] = SINTAB[c]
			1:
				out[angle] = SINTAB[0x100 - c]
			2:
				out[angle] = -SINTAB[c]
			3:
				out[angle] = -SINTAB[0x100 - c]
	return out


static var _atan_table := PackedByteArray()
static var _sin_turn := _whole_turn()  # packed: safe from the sound's thread


static func _load_atan_table(image: PackedByteArray) -> void:
	var at: int = BtoData.SYMBOLS["atantable"]
	_atan_table = image.slice(at, at + 257)


## polarAngle (seg012.asm). Arguments in the original's order: x or z first,
## then the other axis.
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
	return _rb(a) if bits == 8 else _r16(a)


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
		_wb(a, value & 0xFF)
	else:
		_w16(a, value)


func _r16(a: int) -> int:
	if a < 0 or a + 1 >= mem.size():
		_fault("memory access out of range: %d" % a)
		return 0
	return mem[a] | (mem[a + 1] << 8)


func _r16s(a: int) -> int:
	return _to_signed(_r16(a), 16)


func _r32s(a: int) -> int:
	return _to_signed(_r16(a) | (_r16(a + 2) << 16), 32)


func _w16(a: int, v: int) -> void:
	if a < 0 or a + 1 >= mem.size():
		_fault("memory access out of range: %d" % a)
		return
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


## player_op (seg001.asm) from `mov al, state.field_45B` to the end: path piece,
## guide point, wrong way and penalty state.
func run_player_op_tail() -> void:
	crash_calls.clear()
	_start("player_op_tail", [0])


## sub_2298C (seg005.asm): moves state.game_vec1 and picks field_3F7.
func run_camera_follow() -> void:
	_start("sub_2298C", [])


## update_frame (seg003.asm) from `cmp followOpponentFlag, 0` to loc_1A4D6: the
## camera position, heading and pitch.
func run_camera_pose(mode: int) -> Dictionary:
	_touch()
	mem[_sym("cameramode")] = mode
	_start("update_frame_camera", [])
	# the prologue pushed bp and set bp = sp: locals are below bp
	var bp := camera_bp
	return {"pos": Vector3i(_r16s(bp - 88), _r16s(bp - 86), _r16s(bp - 84)), "heading": _r16s(bp - 92), "pitch": _r16s(bp - 250)}
