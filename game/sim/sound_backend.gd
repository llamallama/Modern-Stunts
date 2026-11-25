class_name SoundBackend
extends RefCounted
## A sound card that Race calls each tick (Sound is the original's). Swap live:
## SoundPlayer.stop(), set Race.sound, begin_race, SoundPlayer.build().

## Its files and machine are there.
var ok := false


func begin_race(_race: Race) -> void:
	pass


## After each tick (update_gamestate's end).
func tick(_race: Race) -> void:
	pass


func end_race() -> void:
	pass


## For plugins only: the original's effect `effect` (audio_unk3's number) on
## car `car`'s voice; false when it cannot.
func play_effect(_effect: int, _car: int) -> bool:
	return false


## For plugins: `channel` AdLib 0-8 or MIDI 0-15, `velocity` 1-127; false if
## it can't. A null `instrument` is the MT-32 channel's or AdLib DEFAULT_PATCH.
func note_on(_channel: int, _note: int, _velocity: int, _instrument: Variant) -> bool:
	return false


func note_off(_channel: int, _note: int) -> void:
	pass


## is_in_replay then audio_carstate: stopped, the cars are silent and catch-up
## ticks make no sound.
func set_stopped(_on: bool) -> void:
	pass


func stream() -> AudioStream:
	return null


## For a backend that feeds the playback itself.
func started(_playback: AudioStreamPlayback) -> void:
	pass


func stopped() -> void:
	pass


## file_load_audiores, e.g. "skidtitl", "skidms", "TITL"; read the song through
## GameFiles (as Sound._read_file does) so a plugin's song can stand in.
func play_song(_song: String, _voice: String, _part: String) -> void:
	pass


## audio_unload
func stop_song() -> void:
	pass


## The song stop is still fading out (its timer waits); the menus wait for it.
func busy() -> bool:
	return false


func finish_waits() -> void:
	pass


## While busy(): moves the song fade's timer on by `seconds` of frame time when
## nothing is pulling the stream (only the audio thread moves it otherwise).
func advance_timer_if_idle(_seconds: float) -> void:
	pass


## is_audioloaded
func song_loaded() -> bool:
	return false


## audio_toggle_flag2 (music) and audio_toggle_flag6 (effects): 1 when on.
var _music := 1
var _effects := 1


func toggle_music() -> int:
	_music ^= 1
	return _music


func toggle_effects() -> int:
	_effects ^= 1
	return _effects
