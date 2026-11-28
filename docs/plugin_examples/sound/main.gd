extends StuntsPlugin
## Sound example: a falling bell on each crash, lower for the opponent's car.

## Design choices: the bell's pitch at its start and end, its length, its
## loudness out of 32767, and the opponent's pitch.
const START_HZ := 880.0
const END_HZ := 220.0
const SECONDS := 0.8
const LOUDNESS := 12000.0
const OPPONENT_PITCH := 0.8
const RATE := 22050

var _bell: AudioStreamWAV


func _plugin_loaded() -> void:
	_bell = _falling_tone()
	sound.add_listener(RaceState.SOUND_CRASH, _crashed)


## A crash event is [number, car].
func _crashed(event: Array) -> void:
	var handle := sound.play(_bell, 0.0, 1.0 if event[1] == 0 else OPPONENT_PITCH)
	sound.fade_out(handle, SECONDS / 2, SECONDS / 2)


static func _falling_tone() -> AudioStreamWAV:
	var frames := int(RATE * SECONDS)
	var data := PackedByteArray()
	data.resize(frames * 2)
	var phase := 0.0
	for i in frames:
		phase += TAU * lerpf(START_HZ, END_HZ, float(i) / frames) / RATE
		data.encode_s16(i * 2, int(sin(phase) * LOUDNESS))
	var wav := AudioStreamWAV.new()
	wav.format = AudioStreamWAV.FORMAT_16_BITS
	wav.mix_rate = RATE
	wav.data = data
	return wav
