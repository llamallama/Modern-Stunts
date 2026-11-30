extends StuntsPlugin
## Input example: a horn that sounds while its button is held, and rumbles
## the controller. The Controls pages can rebind it.

const ACTION := "horn.honk"
## Design choices: the horn's pitch, its loudness out of 32767, and the
## rumble's weak motor, strong motor and seconds.
const HZ := 330
const LOUDNESS := 9000.0
const RUMBLE_WEAK := 0.6
const RUMBLE_STRONG := 0.2
const RUMBLE_SECONDS := 0.15
## One second of samples holds HZ whole waves, so the loop has no click.
const RATE := 22050

var _tone: AudioStreamWAV
var _handle := -1


func _plugin_loaded() -> void:
	if not input.add_action(ACTION, {"label": "Horn", "keys": ["G"], "pad": ["face_left"], "cosmetic": true}):
		fail("the action %s is taken" % ACTION)
		return
	_tone = _looping_tone()


func _action_pressed(action_id: String) -> void:
	if action_id == ACTION and not sound.playing(_handle):
		_handle = sound.play(_tone)
		input.rumble(-1, RUMBLE_WEAK, RUMBLE_STRONG, RUMBLE_SECONDS)


func _action_released(action_id: String) -> void:
	if action_id == ACTION:
		sound.stop(_handle)


static func _looping_tone() -> AudioStreamWAV:
	var data := PackedByteArray()
	data.resize(RATE * 2)
	for i in RATE:
		data.encode_s16(i * 2, int(sin(TAU * HZ * i / RATE) * LOUDNESS))
	var wav := AudioStreamWAV.new()
	wav.format = AudioStreamWAV.FORMAT_16_BITS
	wav.mix_rate = RATE
	wav.data = data
	wav.loop_mode = AudioStreamWAV.LOOP_FORWARD
	wav.loop_end = RATE
	return wav
