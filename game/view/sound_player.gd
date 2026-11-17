class_name SoundPlayer
extends RefCounted
## Plays a SoundBackend's stream. To swap backends while the game runs: stop(), then build() with
## the new one (after its begin_race).

var _backend: SoundBackend
var _player: AudioStreamPlayer


func build(parent: Node, backend: SoundBackend) -> void:
	_backend = backend
	_player = AudioStreamPlayer.new()
	_player.stream = backend.stream()
	parent.add_child(_player)
	if _player.stream == null:
		return  # a backend with no stream of its own (a plugin's silent card)
	_player.play()
	backend.started(_player.get_stream_playback())


func stop() -> void:
	if _player == null:
		return
	_player.stop()
	_backend.stopped()
	_player.queue_free()
	_player = null
	_backend = null
