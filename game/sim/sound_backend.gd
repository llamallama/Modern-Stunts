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


## What SoundPlayer plays.
func stream() -> AudioStream:
	return null


## SoundPlayer started playing stream(): for a backend that feeds the playback itself.
func started(_playback: AudioStreamPlayback) -> void:
	pass


## SoundPlayer stopped.
func stopped() -> void:
	pass
