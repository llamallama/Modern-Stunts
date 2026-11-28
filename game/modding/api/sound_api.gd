extends "api_group.gd"
## The entry object's `sound`: sound cards, sound events, streams by handle,
## the card's effects and notes. Switch-off stops and removes them all.

## Handle -> player, for the sounds not yet seen ended.
var _players := {}
## The handles given so far; each is below this.
var _handle_count := 0
## The notes the plugin started, as Vector2i(channel, note).
var _started_notes := {}


func _init(record: PluginRecord) -> void:
	super(record, "sound")


## Sound card `card_id` on the Options menu (spec keys in sound.md). False
## without make, or for an empty or taken id.
func add_card(card_id: String, spec: Dictionary) -> bool:
	if _off("add_card"):
		return false
	if card_id.is_empty():
		return _refuse("add_card", "a card id is empty")
	if not _sounds().find(card_id).is_empty():
		return _refuse("add_card", "card %s is taken" % card_id)
	if not (spec.get("make") is Callable):
		return _refuse("add_card", "card %s has no make" % card_id)
	var owner := _id()
	var make: Callable = spec["make"]
	var card := spec.duplicate()
	card["id"] = card_id
	card["make"] = func(_game_dir: String) -> Variant: return PluginHost.call_as(owner, make)
	return _sounds().add_backend(card, owner)


## The number of sound event `event_id`, the same all launch. -1 for an empty
## id.
func event_number(event_id: String) -> int:
	if _off("event_number"):
		return -1
	if event_id.is_empty():
		_refuse("event_number", "an event id is empty")
		return -1
	return _sounds().event_kind(event_id)


## `fn`(event) for each sound event of `number` (sound.md). False for a number
## that no event has.
func add_listener(number: int, fn: Callable) -> bool:
	if _off("add_listener"):
		return false
	if not (number in [RaceState.SOUND_CRASH, RaceState.SOUND_HIT] or _sounds().is_plugin_kind(number)):
		return _refuse("add_listener", "no sound event has number %d" % number)
	_sounds().on_event(number, fn, _id())
	return true


## Sends a sound event, whose first item is its number. False for a number
## that event_number did not give.
func emit(event: Array) -> bool:
	if _off("emit"):
		return false
	var number: Variant = event[0] if not event.is_empty() else null
	if not (number is int) or not _sounds().is_plugin_kind(number):
		return _refuse("emit", "event_number did not give %s" % str(number))
	_sounds().emit(event)
	return true


## Plays `stream` as a sound effect and returns its handle. -1 for a null
## stream, and -1 with no warning while the sound effects are off.
func play(stream: AudioStream, volume_db := 0.0, pitch := 1.0) -> int:
	if _off("play"):
		return -1
	if stream == null:
		_refuse("play", "the stream is null")
		return -1
	return _handle_of(_sounds().play(stream, volume_db, pitch, _id()))


## Plays `stream` as music, which follows the music switch. `ended` runs at
## its end. Its handle, -1 for a null stream.
func play_music(stream: AudioStream, volume_db := 0.0, ended := Callable()) -> int:
	if _off("play_music"):
		return -1
	if stream == null:
		_refuse("play_music", "the stream is null")
		return -1
	return _handle_of(_sounds().play_music(stream, volume_db, ended, _id()))


## True while sound `handle` plays or waits for the music switch.
func playing(handle: int) -> bool:
	if _off("playing") or _not_mine("playing", handle):
		return false
	var player: Variant = _live(handle)
	return player != null and not (player as Node).get_meta(SoundRegistry.HELD, false)


## Stops sound `handle` after `delay` seconds. False for a delay below 0.
func stop(handle: int, delay := 0.0) -> bool:
	if _off("stop") or _not_mine("stop", handle):
		return false
	if delay < 0.0:
		return _refuse("stop", "the delay %s is below 0" % delay)
	_sounds().stop(_live(handle), delay)
	return true


## Fades sound `handle` out over `seconds` after `delay`. False for `seconds`
## not above 0 or a delay below 0.
func fade_out(handle: int, seconds: float, delay := 0.0) -> bool:
	if _off("fade_out") or _not_mine("fade_out", handle):
		return false
	if seconds <= 0.0:
		return _refuse("fade_out", "%s seconds is not above 0" % seconds)
	if delay < 0.0:
		return _refuse("fade_out", "the delay %s is below 0" % delay)
	_sounds().fade_out(_live(handle), seconds, delay)
	return true


## Holds sound `handle` where it is, or lets it go on.
func set_paused(handle: int, on: bool) -> bool:
	if _off("set_paused") or _not_mine("set_paused", handle):
		return false
	_sounds().set_paused(_live(handle), on)
	return true


## Sound `handle`'s volume. A fade under way goes on from it.
func set_volume(handle: int, volume_db: float) -> bool:
	if _off("set_volume") or _not_mine("set_volume", handle):
		return false
	_sounds().set_volume(_live(handle), volume_db)
	return true


## Lets sound `handle` play to its stream's end without looping.
func stop_looping(handle: int) -> bool:
	if _off("stop_looping") or _not_mine("stop_looping", handle):
		return false
	_sounds().stop_looping(_live(handle))
	return true


## Plays sound card effect `effect` for car `car`. False outside a race, in a
## replay, or for no such car. False with no warning while effects are off.
func play_effect(car: int, effect: int) -> bool:
	if _off("play_effect"):
		return false
	var race := _game().current_race()
	if race == null:
		return _refuse("play_effect", "no race is on")
	if race.state.replaying:
		return _refuse("play_effect", "a replay plays")
	if car != 0 and not (car == 1 and race.opponent != null):
		return _refuse("play_effect", "the race has no car %d" % car)
	if _game().settings.effects() == 0:
		return false
	return _sounds().play_effect(effect, car)


## A note (sound.md), ended after `seconds` if above 0. False for one the card
## cannot play. False with no warning while effects are off.
func note_on(channel: int, note: int, velocity := 100, instrument: Variant = null, seconds := 0.0) -> bool:
	if _off("note_on"):
		return false
	if _game().settings.effects() == 0:
		return false
	if not _sounds().note_on(channel, note, velocity, instrument, seconds, _id()):
		return _refuse("note_on", "the card cannot play channel %d note %d" % [channel, note])
	_started_notes[Vector2i(channel, note)] = true
	return true


## Ends the plugin's note. False when the plugin never started it.
func note_off(channel: int, note: int) -> bool:
	if _off("note_off"):
		return false
	if not _started_notes.has(Vector2i(channel, note)):
		return _refuse("note_off", "this plugin never started channel %d note %d" % [channel, note])
	_sounds().note_off_owned(_id(), channel, note)
	return true


## The volume of the menu song that the plugin's menu_song filter gave. False
## while none of its songs plays (no warning).
func set_song_volume(volume_db: float) -> bool:
	if _off("set_song_volume"):
		return false
	if _sounds().song_owner() != _id():
		return false
	_sounds().set_song_volume(volume_db)
	return true


## The sound card in use, such as "mt" or "ad".
func card() -> String:
	if _off("card"):
		return ""
	return SoundRegistry.id_of(_game().sound, _game().sound_card)


func _game() -> Game:
	return _record.host.game


func _sounds() -> SoundRegistry:
	return _record.host.game.sounds


## A new handle for `player`, -1 for none; ended sounds leave the table.
func _handle_of(player: Variant) -> int:
	if player == null:
		return -1
	for handle: int in _players.keys():
		if not _sounds().alive(_players[handle]):
			_players.erase(handle)
	_players[_handle_count] = player
	_handle_count += 1
	return _handle_count - 1


## True, with a warning, for a handle this plugin was never given; -1, the
## handle of a sound that never played, is everyone's.
func _not_mine(call_name: String, handle: int) -> bool:
	if handle >= -1 and handle < _handle_count:
		return false
	_refuse(call_name, "sound %d is not this plugin's" % handle)
	return true


## The player of `handle`, null once it has ended.
func _live(handle: int) -> Variant:
	var player: Variant = _players.get(handle)
	return player if _sounds().alive(player) else null
