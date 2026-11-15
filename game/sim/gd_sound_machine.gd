class_name GdSoundMachine
extends RefCounted
## The GDScript machine for Sound (the tools' reference for the native one, NativeSound in native/,
## with the same methods): the translated sound engine and AdLib driver in a BtoVm, the chip (Opl2)
## on ports 388h/389h, and the original's timer running the callbacks between samples. It plays
## through an AudioStreamGenerator filled from a thread of its own (about a third of a core).

## timer_setup_interrupt: the PIT's 1193182 Hz divided by 11977, about 99.6 callbacks a second.
const TIMER_HZ := 1193182.0 / 11977.0
const OPL_PORT := 0x388
const LATENCY := 0.1  # seconds of samples queued ahead

var vm := BtoVm.new()
var opl: Object  # Opl2
var _latch := 0
var _owed := 0.0  # samples to make before the next timer tick
var _lock := Mutex.new()
var _playback: AudioStreamGeneratorPlayback
var _thread: Thread
var _running := false
var _produced := 0
var _logging := false
var _log := PackedInt32Array()


func _init() -> void:
	opl = ClassDB.instantiate("Opl2")
	vm.enable_sound()
	vm.port_in = _port_in
	vm.port_out = _port_out


## loader(name, packed) -> bytes; this interpreter unpacks files itself.
func set_file_loader(loader: Callable) -> void:
	vm.file_loader = func(name: String) -> PackedByteArray: return loader.call(name, false)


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


func lock() -> void:
	_lock.lock()


func unlock() -> void:
	_lock.unlock()


func sample_rate() -> int:
	return opl.sample_rate()


## The next `frames` stereo samples, with the timer callbacks run at their rate in between.
func render(frames: int) -> PackedVector2Array:
	var out := PackedVector2Array()
	while out.size() < frames:
		# one timer tick's worth at a time, the chip included, so the game's thread never waits long
		_lock.lock()
		if _owed < 1.0:
			for cb in vm.timer_callbacks.duplicate():
				vm.call_far_proc(cb[0], cb[1], [])
			_owed += sample_rate() / TIMER_HZ
		var n := mini(frames - out.size(), int(_owed))
		out.append_array(opl.generate(n))
		_owed -= n
		_produced += n
		_lock.unlock()
	return out


## The tools' check: every port write from now on as (sample, port, value), the sample being how
## many samples were made before it.
func log_ports(on: bool) -> void:
	_logging = on
	_log.clear()


func port_log() -> PackedInt32Array:
	return _log


func stream() -> AudioStream:
	var s := AudioStreamGenerator.new()
	s.mix_rate = sample_rate()
	s.buffer_length = LATENCY
	return s


func started(playback: AudioStreamPlayback) -> void:
	_playback = playback
	_running = true
	_thread = Thread.new()
	_thread.start(_fill)


func stopped() -> void:
	if _thread == null:
		return
	_running = false
	_thread.wait_to_finish()
	_thread = null


func _fill() -> void:
	while _running:
		var n := _playback.get_frames_available()
		if n > 0:
			_playback.push_buffer(render(n))
		else:
			OS.delay_msec(4)


## The AdLib card: the status port at 388h (each read takes about a microsecond of the chip's time,
## which the driver's detection counts on), the address and data ports at 388h and 389h.
func _port_in(port: int) -> int:
	if port == OPL_PORT:
		opl.advance(4)
		return opl.status()
	return 0


func _port_out(port: int, value: int) -> void:
	if _logging:
		_log.append_array([_produced, port, value])
	if port == OPL_PORT:
		_latch = value
	elif port == OPL_PORT + 1:
		opl.write(_latch, value)
