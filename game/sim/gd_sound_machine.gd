class_name GdSoundMachine
extends RefCounted
## NativeSound in GDScript, for the tools: the sound code in a BtoVm, card ports
## and timer. The MT-32 renders silence (its port log is what counts).

## timer_setup_interrupt: the PIT's 1193182 Hz / 11977, about 99.6 Hz.
const TIMER_HZ := 1193182.0 / 11977.0
const OPL_PORT := 0x388
const OPL_DATA := 0x389
const MPU_PORT := 0x330
## Munt's MT-32 output rate (its coarse analog mode).
const MT32_RATE := 32000
## The stream's rate when no card is set up.
const FALLBACK_RATE := 49716

var vm := BtoVm.new()
var opl: Object  # Opl2
var _latch := 0
var _owed := 0.0  # samples to make before the next timer tick
var _ticks_owed := 0.0  # advance_timer's fraction of a tick
var _lock := Mutex.new()
var _produced := 0
var _logging := false
var _log := PackedInt32Array()
var _mt := false
# the MPU-401 and the timer chip's channel 2, as NativeSound's
var _mpu_in: Array[int] = []
var _uart := false
var _pit_reload := 0
var _pit_clocks := 0
var _pit_latch := 0
var _pit_read_high := false
var _pit_write_high := false
var _port61 := 0


## `driver`: a BtoData.DRIVERS key.
func _init(driver := "ad15") -> void:
	opl = ClassDB.instantiate("Opl2")
	vm.enable_sound(driver)
	vm.port_in = _port_in
	vm.port_out = _port_out


func set_card(driver: String, _roms: PackedStringArray) -> bool:
	_mt = driver == "mt15"
	return true


## loader(name, packed) -> bytes; this interpreter unpacks files itself.
func set_file_loader(loader: Callable) -> void:
	vm.file_loader = func(name: String) -> PackedByteArray: return loader.call(name, false)


func set_max_steps(steps: int) -> void:
	vm.max_steps = steps


func stopped() -> bool:
	return vm.stopped


func call_proc(entry: int, args: PackedInt32Array) -> void:
	vm.call_at(entry, Array(args))


func reg(i: int) -> int:
	return vm.regs[i]


func peek(at: int) -> int:
	return vm.mem[at]


func poke(at: int, value: int) -> void:
	vm.poke(at, value)


func r16(at: int) -> int:
	return vm._r16(at)


func w16(at: int, value: int) -> void:
	vm._w16(at, value)


func heap() -> int:
	return vm._heap


func set_heap(value: int) -> void:
	vm._heap = value


func add_timer_callback(offset: int, segment: int) -> void:
	vm.timer_callbacks.append([offset, segment])


func remove_timer_callback(offset: int, segment: int) -> void:
	vm.timer_callbacks.erase([offset, segment])


## BtoVm.timer_waits: on while samples are made.
func set_timer_waits(on: bool) -> void:
	vm.timer_waits = on


## No stream is pulled: only render() makes samples.
func is_pulled() -> bool:
	return false


## Moves the timer on by `seconds`, as render() does by the samples it makes.
func advance_timer(seconds: float) -> void:
	_ticks_owed += seconds * TIMER_HZ
	while _ticks_owed >= 1.0:
		vm.timer_tick()
		_ticks_owed -= 1.0


func is_waiting() -> bool:
	return vm.waiting


func finish_waits() -> void:
	vm.finish_waits()


## For a plugin's note (Sound.note_on).
func write_port(port: int, value: int) -> void:
	_port_out(port, value & 0xFF)


func lock() -> void:
	_lock.lock()


func unlock() -> void:
	_lock.unlock()


func sample_rate() -> int:
	return MT32_RATE if _mt else opl.sample_rate()


func render(frames: int) -> PackedVector2Array:
	var out := PackedVector2Array()
	while out.size() < frames:
		# a timer tick's worth per lock, so the game's thread never waits long
		_lock.lock()
		if _owed < 1.0:
			vm.timer_tick()
			_owed += sample_rate() / TIMER_HZ
		var n := mini(frames - out.size(), int(_owed))
		if _mt:
			var silence := PackedVector2Array()
			silence.resize(n)
			out.append_array(silence)
		else:
			out.append_array(opl.generate(n))
		_owed -= n
		_produced += n
		_lock.unlock()
	return out


## Logs each port write as (samples made before it, port, value).
func log_ports(on: bool) -> void:
	_logging = on
	_log.clear()


func port_log() -> PackedInt32Array:
	return _log


## AdLib 388h/389h, MPU-401 330h/331h, PIT 42h/43h/61h, as NativeSound's.
func _port_in(port: int) -> int:
	match port:
		OPL_PORT:
			opl.advance(4)
			return opl.status()
		MPU_PORT:
			return _mpu_in.pop_front() if not _mpu_in.is_empty() else 0xFF
		0x331:
			return 0x80 if _mpu_in.is_empty() else 0x00
		0x42:
			var value := (_pit_latch >> 8) if _pit_read_high else (_pit_latch & 0xFF)
			_pit_read_high = not _pit_read_high
			_pit_clocks += 1
			return value
		0x61:
			return _port61
	return 0


func _port_out(port: int, value: int) -> void:
	if _logging:
		_log.append_array([_produced, port, value])
	match port:
		OPL_PORT:
			_latch = value
		OPL_DATA:
			opl.write(_latch, value)
		0x331:
			if value == 0xFF:
				_uart = false
				_mpu_in.append(0xFE)
			elif not _uart:
				_uart = value == 0x3F
				_mpu_in.append(0xFE)
		0x43:
			if value & 0xC0 == 0x80:
				if value & 0x30 == 0:
					_pit_latch = _pit_count()
					_pit_read_high = false
				else:
					_pit_write_high = false
		0x42:
			if _pit_write_high:
				_pit_reload = (_pit_reload & 0xFF) | (value << 8)
				_pit_clocks = 0
			else:
				_pit_reload = (_pit_reload & 0xFF00) | value
			_pit_write_high = not _pit_write_high
		0x61:
			_port61 = value


func _pit_count() -> int:
	var period := _pit_reload if _pit_reload != 0 else 0x10000
	return (period - (2 * _pit_clocks) % period) & 0xFFFF
