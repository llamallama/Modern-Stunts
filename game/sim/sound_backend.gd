class_name SoundBackend
extends RefCounted
## What makes the race's sound, at the seam Race calls each tick: the cars' state and the tick's
## RaceState.sound_events. Sound is the original's (faithful) one; another backend (a better-sound
## plugin later) extends this class. SoundPlayer plays any backend's stream(), so one can be swapped
## for another while the game runs: SoundPlayer.stop(), Race.sound = the new one, begin_race(race),
## SoundPlayer.build().

## It can make sound (its files and its machine are there).
var ok := false


## The race's start, before the first tick.
func begin_race(_race: Race) -> void:
	pass


## After each game tick (update_gamestate's end).
func tick(_race: Race) -> void:
	pass


## The race's end: silence.
func end_race() -> void:
	pass


## A plugin's sound (SoundRegistry.play_effect): the original's sound effect `effect` (audio_unk3's
## number) on car `car`'s voice now; false when it cannot (the original never calls this).
func play_effect(_effect: int, _car: int) -> bool:
	return false


## A plugin's note (SoundRegistry.note_on) on the card's own voice `channel` (the AdLib's chip
## channel 0-8, the MT-32's MIDI channel 0-15), MIDI note number `note` at `velocity` (1-127), with
## `instrument` (the card's: see Sound.note_on; null keeps the channel's); false when it cannot.
func note_on(_channel: int, _note: int, _velocity: int, _instrument: Variant) -> bool:
	return false


## The note `note` on `channel` let go.
func note_off(_channel: int, _note: int) -> void:
	pass


## A replay stopped or playing (is_in_replay then audio_carstate): stopped, the cars are silent and the
## ticks run to catch up make no sound.
func set_stopped(_on: bool) -> void:
	pass


## What SoundPlayer plays.
func stream() -> AudioStream:
	return null


## SoundPlayer started playing stream(): for a backend that feeds the playback itself.
func started(_playback: AudioStreamPlayback) -> void:
	pass


## SoundPlayer stopped.
func stopped() -> void:
	pass


## file_load_audiores: a menu song by the original's names (song file, voice file, part, e.g.
## "skidtitl", "skidms", "TITL"), playing until stop_song. A backend reads the song file through
## GameFiles (as Sound._read_file does), so a plugin's song stands in for the original's.
func play_song(_song: String, _voice: String, _part: String) -> void:
	pass


## audio_unload: the song stops.
func stop_song() -> void:
	pass


## The original's song stop still fading out (its timer waits): the menus wait for it.
func busy() -> bool:
	return false


## The song stop's remaining waits pass at once.
func finish_waits() -> void:
	pass


## is_audioloaded: a song was started and not stopped.
func song_loaded() -> bool:
	return false


## audio_toggle_flag2 (music) and audio_toggle_flag6 (sound effects): 1 when now on, else 0. Without
## a sound of its own a backend only keeps the switches.
var _music := 1
var _effects := 1


func toggle_music() -> int:
	_music ^= 1
	return _music


func toggle_effects() -> int:
	_effects ^= 1
	return _effects
