class_name SoundRegistry
extends RefCounted
## The game's sound as tables plugins add to (Game.sounds; not in the original). With nothing added it
## is the vanilla sound: the AdLib and the MT-32, nothing mixed over them, the original's menu songs.
## No flags or env vars.
##
## Backends (add_backend): the sound cards the Options menu's Sound card button goes through, in the
## order added after the game's own "ad" (AdLib) and "mt" (MT-32, there with its ROMs: Sound.mt32_roms).
## The button shows the current one's label and picks the next one there, round to the first; greyed
## when no other is there (the AdLib without MT-32 ROMs and no plugin's). A backend's make(data_dir)
## returns a SoundBackend (Game.switch_card; one that fails, ok false, gives the AdLib). The pick is kept
## in settings.cfg; a plugin's is made once the plugins are loaded (the AdLib until then).
## Events (event_kind, on_event, emit): RaceState.sound_events holds the sounds of each tick, the
## original's kinds (SOUND_CRASH, SOUND_HIT) in the original's order; kinds from event_kind(name)
## (RaceState.SOUND_PLUGIN and up) are plugins', which the original's sound passes over. After each
## tick (TrackView) every event of the tick goes to the listeners of its kind, fn(event: Array), the
## original's kinds too (to hear a crash, say); not while a replay is stopped or catching up
## (is_in_replay), as the original's sound. No plugin code runs inside a tick, so a plugin sends its
## own events with emit([kind, car, ...]) from anywhere (race_frame, a listener, a timer): they go to
## the listeners at once, and never into the race's state.
## Mixing (play, play_effect, note_on): a plugin's sound over the race's or the menus', while the sound
## effects are on: an AudioStream (from StuntsPlugin.load_sound) on its own player, which stop,
## fade_out and stop_looping end (playing says whether it still plays); one of the
## original's sound effects (audio_unk3's number, as a car's hit or landing plays it) on a car's voice
## of the current card (SoundBackend.play_effect: during a race only, the cars' engine voices being the
## race's); or a note on the current card's own voice, in the menus too (SoundBackend.note_on: an AdLib
## channel with an operator patch, or an MT-32 MIDI channel with a program; game.sound_card says which).
## Menu songs (play_song, the menu_song FILTER hook): Menus.file_load_audiores's song file, voice file
## and part go through the hook as a Dictionary {song, voice, part, stream}; a plugin changes the names
## (other songs of the game files, GameFiles: a plugin's own .KMS too; voices only the game folder's)
## or sets stream to an AudioStream, which then plays looped on the music switch in the card's place
## until audio_unload. A key the hook's result lacks keeps its value.

## At most this many plugin sounds at once; the oldest stops for a new one.
const VOICES := 16

## The backends: {id, label, make, available, owner}.
var backends: Array[Dictionary] = []
## Set by Game: the program (its sound, settings and plugins: the menu_song hook).
var game: Game
var _kinds := {}
## kind -> [[fn, owner], ...] in the order added.
var _listeners := {}
## The plugin sounds' players playing, oldest first (untyped: a freed one is never read as a player).
var _players: Array = []
## A plugin sound's player (its instance id) -> the plugin that played it (PluginHost.acting).
var _player_owner := {}
var _song_player: AudioStreamPlayer


func _init() -> void:
	backends.append({"id": "ad", "label": "AdLib", "owner": "",
		"make": func(dir: String) -> SoundBackend: return Sound.new(dir, Sound.NATIVE, false, "ad"),
		"available": func() -> bool: return true})
	backends.append({"id": "mt", "label": "MT-32", "owner": "",
		"make": func(dir: String) -> SoundBackend: return Sound.new(dir, Sound.NATIVE, false, "mt"),
		"available": func() -> bool: return not Sound.mt32_roms().is_empty()})


## A sound card for the Options menu's button: `backend` has id (String, unique, not "ad" or "mt"),
## label (String) and make (Callable(data_dir: String) -> SoundBackend), and may have available
## (Callable() -> bool, whether it can be picked now); for plugin `owner`. False, with a warning, when
## it lacks one of them or its id is taken.
func add_backend(backend: Dictionary, owner := "") -> bool:
	var id: Variant = backend.get("id")
	if not (id is String) or str(id).is_empty() or not (backend.get("make") is Callable):
		push_warning("%sa sound backend needs an id (String) and make (Callable); not added." % _tag(owner))
		return false
	if not find(id).is_empty():
		push_warning("%ssound backend %s is already there; not added." % [_tag(owner), id])
		return false
	var entry := backend.duplicate()
	entry["label"] = str(backend.get("label", id))
	if not (entry.get("available") is Callable):
		entry["available"] = func() -> bool: return true
	entry["owner"] = PluginHost.owner_or(owner)
	backends.append(entry)
	return true


## Backend `id`'s entry, {} when there is none.
func find(id: String) -> Dictionary:
	for b in backends:
		if b["id"] == id:
			return b
	return {}


## Backend `id` is there and can be picked now (its available()).
func available(id: String) -> bool:
	var b := find(id)
	return not b.is_empty() and bool((b["available"] as Callable).call())


## Backend `id`'s label ("AdLib" for one not there).
func label(id: String) -> String:
	return str(find(id).get("label", "AdLib"))


## The backend after `current` that is there now, round to the first; "" when none but `current` is.
func next_backend(current: String) -> String:
	var at := -1
	for i in backends.size():
		if backends[i]["id"] == current:
			at = i
	for k in range(1, backends.size() + 1):
		var b: Dictionary = backends[(at + k) % backends.size()]
		if b["id"] != current and bool((b["available"] as Callable).call()):
			return b["id"]
	return ""


## Backend `id` made for the game folder `data_dir`; null when there is none or it made no SoundBackend.
func make(id: String, data_dir: String) -> SoundBackend:
	var b := find(id)
	if b.is_empty():
		return null
	var made: Variant = (b["make"] as Callable).call(data_dir)
	if made is SoundBackend:
		return made
	push_warning("%ssound backend %s made no SoundBackend." % [_tag(b["owner"]), id])
	return null


## The id of `backend`, made for `asked`: the game's own cards ("ad", "mt") by the driver the Sound
## runs (the MT-32 without its ROMs runs the AdLib's); any other as asked, a plugin's Sound too.
static func id_of(backend: SoundBackend, asked: String) -> String:
	if asked in GameSettings.CARDS and backend is Sound:
		return "mt" if (backend as Sound).driver == "mt15" else "ad"
	return asked


## The event kind named `name` (a plugin's, such as "horn.honk"), RaceState.SOUND_PLUGIN and up, the same
## for the same name all launch.
func event_kind(event_name: String) -> int:
	if not _kinds.has(event_name):
		_kinds[event_name] = RaceState.SOUND_PLUGIN + _kinds.size()
	return _kinds[event_name]


## `fn(event: Array)` hears every event of `kind` after each tick, for plugin `owner`.
func on_event(kind: int, fn: Callable, owner := "") -> void:
	if not _listeners.has(kind):
		_listeners[kind] = []
	_listeners[kind].append([fn, PluginHost.owner_or(owner)])


## Everything plugin `owner` put here gone (switched off, PluginHost.switch): its sound cards (Game
## puts the game's own card back when its was on), its listeners, its sounds playing. The event kinds
## stay: a name keeps its number all launch.
func remove_owner(owner: String) -> void:
	backends = backends.filter(func(b: Dictionary) -> bool: return b["owner"] != owner or str(b["owner"]).is_empty())
	for kind: int in _listeners.keys():
		_listeners[kind] = _listeners[kind].filter(func(l: Array) -> bool: return l[1] != owner)
		if _listeners[kind].is_empty():
			_listeners.erase(kind)
	for p: Variant in _players.duplicate():
		if is_instance_valid(p) and _player_owner.get((p as Object).get_instance_id(), "") == owner:
			_end(p)


## TrackView after a tick: the tick's events to their listeners, unless `silent` (is_in_replay).
func after_tick(race: Race, silent: bool) -> void:
	if _listeners.is_empty() or silent:
		return
	for e: Array in race.state.sound_events:
		for listener: Array in _listeners.get(e[0], []):
			_call_as(listener, e)


## A plugin's event `event` ([kind, car, ...]) to the listeners of its kind now.
func emit(event: Array) -> void:
	if event.is_empty():
		return
	for listener: Array in _listeners.get(event[0], []):
		_call_as(listener, event)


## `listener` ([fn, owner]) called with a copy of `event` as its plugin's code (PluginHost.acting), so
## what it registers or plays is its plugin's.
static func _call_as(listener: Array, event: Array) -> void:
	var fn: Callable = listener[0]
	if not fn.is_valid():
		return
	var was := PluginHost.acting
	PluginHost.acting = listener[1]
	fn.call(event.duplicate())
	PluginHost.acting = was


## `stream` played over the game's sound at `volume_db` and `pitch`, while the sound effects are on;
## its player, null when it does not play. A looping stream (AudioStreamWAV's loop_mode, an Ogg's or
## MP3's loop) plays a copy of its own, so that stop_looping lets this one play out alone. The player
## is the plugin's to read or change (volume_db, pitch_scale) until it ends: it is freed when its
## sound has played out, stop or fade_out has ended it, or a new sound took its place (VOICES); keep
## it only to pass to the calls below (they take it untyped: an ended, freed one is nothing to do).
## `owner` is the plugin it is of (default the one whose code runs, PluginHost.acting): switched off,
## its sounds stop (remove_owner).
func play(stream: AudioStream, volume_db := 0.0, pitch := 1.0, owner := "") -> AudioStreamPlayer:
	if stream == null or game == null or game.settings.effects() == 0:
		return null
	_players = _players.filter(func(p: Variant) -> bool: return is_instance_valid(p) and not (p as AudioStreamPlayer).is_queued_for_deletion())
	if _players.size() >= VOICES:
		_end(_players[0])
	var player := AudioStreamPlayer.new()
	player.stream = stream.duplicate() if _loops(stream) else stream
	player.volume_db = volume_db
	player.pitch_scale = pitch
	player.finished.connect(_end.bind(player))
	game.add_child(player)
	player.play()
	_players.append(player)
	owner = PluginHost.owner_or(owner)
	if owner != "":
		_player_owner[player.get_instance_id()] = owner
	return player


## `player` (one play gave) is still playing: not ended, faded out or taken over.
func playing(player: Variant) -> bool:
	return _ours(player) and (player as AudioStreamPlayer).playing


## `player`'s sound stops at once (after `delay` seconds when above 0) and the player is freed.
func stop(player: Variant, delay := 0.0) -> void:
	if not _ours(player):
		return
	if delay > 0.0:
		_fade(player, delay, 0.0)
	else:
		_end(player)


## `player`'s sound fades out over `seconds`, starting after `delay`, and the player is then freed.
## A second fade_out or stop of the same player replaces this one.
func fade_out(player: Variant, seconds := 0.1, delay := 0.0) -> void:
	if _ours(player):
		_fade(player, delay, maxf(seconds, 0.0))


## `player`'s looping sound stops looping: it plays on from where it is to the stream's end (a WAV's
## part after its loop end), and the player is then freed. No change for a stream that does not loop.
func stop_looping(player: Variant) -> void:
	if not _ours(player) or not _loops((player as AudioStreamPlayer).stream):
		return
	var s := (player as AudioStreamPlayer).stream
	if s is AudioStreamWAV:
		(s as AudioStreamWAV).loop_mode = AudioStreamWAV.LOOP_DISABLED
	elif s is AudioStreamOggVorbis:
		(s as AudioStreamOggVorbis).loop = false
	elif s is AudioStreamMP3:
		(s as AudioStreamMP3).loop = false


## Every plugin sound playing (play's, of any plugin) stops.
func stop_all() -> void:
	for p: Variant in _players.duplicate():
		if is_instance_valid(p):
			_end(p)
	_players.clear()
	_player_owner.clear()


## `player` is one of the plugin sounds' players that has not ended.
func _ours(player: Variant) -> bool:
	return player != null and is_instance_valid(player) and player in _players and not (player as AudioStreamPlayer).is_queued_for_deletion()


func _fade(player: AudioStreamPlayer, delay: float, seconds: float) -> void:
	var old: Variant = player.get_meta("sound_registry_fade", null)
	if old is Tween and (old as Tween).is_valid():
		(old as Tween).kill()
	var tween := player.create_tween()
	if delay > 0.0:
		tween.tween_interval(delay)
	if seconds > 0.0:
		tween.tween_property(player, "volume_db", -60.0, seconds)
	tween.tween_callback(_end.bind(player))
	player.set_meta("sound_registry_fade", tween)


## The player stopped, out of the list and freed.
func _end(player: Variant) -> void:
	_players.erase(player)
	if is_instance_valid(player):
		_player_owner.erase((player as Object).get_instance_id())
	if is_instance_valid(player) and not (player as Node).is_queued_for_deletion():
		(player as AudioStreamPlayer).stop()
		(player as Node).queue_free()


static func _loops(stream: AudioStream) -> bool:
	if stream is AudioStreamWAV:
		return (stream as AudioStreamWAV).loop_mode != AudioStreamWAV.LOOP_DISABLED
	if stream is AudioStreamOggVorbis:
		return (stream as AudioStreamOggVorbis).loop
	if stream is AudioStreamMP3:
		return (stream as AudioStreamMP3).loop
	return false


## The original's sound effect `effect` (audio_unk3's number) on car `car`'s voice (0 the player, 1
## the opponent) of the current card, while the sound effects are on; false when it cannot play (no
## race, no such car, a replay stopped).
func play_effect(effect: int, car := 0) -> bool:
	return game != null and game.sound != null and game.settings.effects() != 0 and game.sound.play_effect(effect, car)


## A note on the current card's voice `channel` (SoundBackend.note_on: the AdLib's channel 0-8 with
## `instrument` an 11-byte operator patch, the MT-32's MIDI channel 0-15 with `instrument` a program),
## MIDI note `note` at `velocity`, while the sound effects are on, until note_off or after
## `seconds` when it is above 0; false when it does not play.
func note_on(channel: int, note: int, velocity := 100, instrument: Variant = null, seconds := 0.0) -> bool:
	if game == null or game.sound == null or game.settings.effects() == 0:
		return false
	var backend := game.sound
	if not backend.note_on(channel, note, velocity, instrument):
		return false
	if seconds > 0.0:
		var off := func() -> void:
			if game.sound == backend:  # a card switched meanwhile has let go of it already
				backend.note_off(channel, note)
		game.get_tree().create_timer(seconds).timeout.connect(off)
	return true


## The note `note` on `channel` let go.
func note_off(channel: int, note: int) -> void:
	if game != null and game.sound != null:
		game.sound.note_off(channel, note)


## file_load_audiores through the menu_song hook: the card's song, or a plugin's stream instead.
func play_song(names: PackedStringArray) -> void:
	stop_song()
	var wanted := {"song": names[0], "voice": names[1], "part": names[2], "stream": null}
	var host := game.plugins if game != null else null
	if host != null and host.joined("menu_song"):
		var out: Variant = host.filter_hook("menu_song", wanted.duplicate())
		if out is Dictionary:
			wanted.merge(out, true)  # a key it leaves out keeps its value
	if wanted.get("stream") is AudioStream:
		_song_player = AudioStreamPlayer.new()
		_song_player.stream = wanted["stream"]
		_song_player.finished.connect(_song_player.play)  # looped
		game.add_child(_song_player)
		if game.settings.music() != 0:
			_song_player.play()
		return
	if game.sound != null:
		game.sound.play_song(str(wanted["song"]), str(wanted["voice"]), str(wanted["part"]))


## A plugin's song stream stops (audio_unload, a race's start).
func stop_song() -> void:
	if _song_player != null:
		_song_player.queue_free()
		_song_player = null


## A plugin's song stream is playing (is_audioloaded).
func song_playing() -> bool:
	return _song_player != null


## The music switch: a plugin's song stream on or off.
func set_music(on: int) -> void:
	if _song_player == null:
		return
	if on != 0 and not _song_player.playing:
		_song_player.play()
	elif on == 0:
		_song_player.stop()


static func _tag(owner: String) -> String:
	return "[%s] " % owner if owner != "" else ""
