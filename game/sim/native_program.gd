class_name NativeProgram
extends RefCounted
## BtoData's translated program, jump tables and driver offsets packed into ints for the C++
## interpreter (native/src/bto_core.h: NativeSound, NativeTrack), once per run. An instruction is
## RECORD ints: opcode, bits, then the destination and the source as kind, a, b, c, d (kind -1 none,
## 0 register, 1 immediate, 2 memory, 3 pc, 4 table index and register, 5 native index).

const RECORD := 12

static var _program := PackedInt32Array()
static var _natives := PackedStringArray()
static var _table_names: Array = []
static var _tables: Array = []
static var _drivers := {}  # name -> offset, pc pairs


## Gives `native` (a NativeSound) the memory of a sound BtoVm and BtoData's program, with the sound driver
## `driver` (BtoData.DRIVERS).
static func load_into(native: Object, driver := "ad15") -> void:
	var vm := BtoVm.new()
	var mem := vm.mem
	mem.resize(BtoVm.SOUND_MEMORY)
	native.set_memory(mem)
	load_program(native, driver)


## Gives `native` (a NativeSound or NativeTrack, its memory already set) BtoData's program, jump
## tables, the offsets of the sound driver `driver` (BtoData.DRIVERS) and the helpers' tables.
static func load_program(native: Object, driver := "ad15") -> void:
	if _program.is_empty():
		_load_table_names()
		for name in _table_names:
			_tables.append(PackedInt32Array(BtoData.TABLES[name]))
		for name in BtoData.DRIVERS:
			var pairs := PackedInt32Array()
			for offset in BtoData.DRIVERS[name]:
				pairs.append(offset)
				pairs.append(BtoData.DRIVERS[name][offset])
			_drivers[name] = pairs
		_program = pack(BtoData.PROGRAM, _natives)
	native.set_program(_program, _natives)
	native.set_tables(_tables, _drivers[driver])
	native.set_helpers(PackedInt32Array(BtoVm.SINTAB), BtoData.SYMBOLS["atantable"], BtoData.SYMBOLS["audio_filetemp"])


## Packs `program` (BtoData.PROGRAM's form); the native names it calls are added to `natives`.
static func pack(program: Array, natives: PackedStringArray) -> PackedInt32Array:
	_load_table_names()
	var out := PackedInt32Array()
	out.resize(program.size() * RECORD)
	var at := 0
	for ins in program:
		out[at] = ins[0]
		out[at + 1] = ins[1]
		_operand(out, at + 2, ins[2], natives)
		_operand(out, at + 7, ins[3], natives)
		at += RECORD
	return out


## The jump tables' names in BtoData.TABLES' order (a table operand's index), once.
static func _load_table_names() -> void:
	if _table_names.is_empty():
		_table_names = BtoData.TABLES.keys()


static func _operand(out: PackedInt32Array, at: int, o, natives: PackedStringArray) -> void:
	out[at] = -1
	if o == null:
		return
	var kind: int = o[0]
	out[at] = kind
	match kind:
		0, 1, 3:
			out[at + 1] = o[1]
		2:
			for k in 4:
				out[at + 1 + k] = o[1 + k]
		4:  # a jump table, indexed by bx unless another register is given
			out[at + 1] = _table_names.find(o[1])
			out[at + 2] = o[2] if o.size() > 2 else 3
		5:
			var i := natives.find(o[1])
			if i < 0:
				i = natives.size()
				natives.append(o[1])
			out[at + 1] = i
