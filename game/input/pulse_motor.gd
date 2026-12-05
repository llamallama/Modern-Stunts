class_name PulseMotor
extends RefCounted
## A handheld's motor that only switches on and off, given by --rumble-fd,
## pulsed for a controller's two motors; NativeMotor runs the pulses.

## The beat runs from a buzz for the weak motor alone to a low rumble for the
## strong one alone. Design choices, from feel tests on an RG35XX Pro.
const WEAK_PERIOD := 0.01
const STRONG_PERIOD := 0.02
## The share of a beat the motor runs, from the lowest level to full. Design
## choices; the top stays below always on, which felt too strong.
const MIN_DUTY := 0.28
const MAX_DUTY := 0.8

var _motor: Object


## `fd`: --rumble-fd's value. Null, with a warning, when it is not an open
## device that can rumble or the native library is missing.
static func open(fd: String) -> PulseMotor:
	if not fd.is_valid_int():
		push_warning("[controllers] --rumble-fd=%s is not a file number" % fd)
		return null
	if not ClassDB.class_exists("NativeMotor"):
		push_warning("[controllers] --rumble-fd needs the native library")
		return null
	var motor: Object = ClassDB.instantiate("NativeMotor")
	if not motor.open(int(fd)):
		push_warning("[controllers] --rumble-fd=%s cannot rumble" % fd)
		return null
	var out := PulseMotor.new()
	out._motor = motor
	return out


## weak and strong as Controllers.rumble takes them, 0 to 1.
func rumble(weak: float, strong: float, seconds: float) -> void:
	var level := maxf(weak, strong)
	if level <= 0.0:
		_motor.stop()
		return
	var period := lerpf(WEAK_PERIOD, STRONG_PERIOD, strong / (weak + strong))
	_motor.pulse(period, lerpf(MIN_DUTY, MAX_DUTY, level), seconds)


func stop() -> void:
	_motor.stop()


func close() -> void:
	_motor.close()
