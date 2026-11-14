class_name SoundPlayer
extends RefCounted
## Plays a Sound: an AudioStreamGenerator at the chip's rate, filled from a thread of its own (the
## sound engine runs in the interpreter and takes a good part of a core).

const LATENCY := 0.1  # seconds of samples queued ahead

var _sound: Sound
var _player: AudioStreamPlayer
var _playback: AudioStreamGeneratorPlayback
var _thread: Thread
var _running := false


func build(parent: Node, sound: Sound) -> void:
	_sound = sound
	var stream := AudioStreamGenerator.new()
	stream.mix_rate = sound.sample_rate
	stream.buffer_length = LATENCY
	_player = AudioStreamPlayer.new()
	_player.stream = stream
	parent.add_child(_player)
	_player.play()
	_playback = _player.get_stream_playback()
	_running = true
	_thread = Thread.new()
	_thread.start(_fill)


func stop() -> void:
	if _thread == null:
		return
	_running = false
	_thread.wait_to_finish()
	_thread = null


func _fill() -> void:
	while _running:
		var n := _playback.get_frames_available()
		if n > 0:
			_playback.push_buffer(_sound.render(n))
		else:
			OS.delay_msec(4)
