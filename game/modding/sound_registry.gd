class_name SoundRegistry
extends RefCounted
## The game's sound as tables plugins add to (Game.sounds); with nothing added,
## the original's. docs/plugins/sound.md has the API.

## At most this many plugin sounds at once; the oldest stops for a new one.
const VOICES := 16
## Player metadata: play() has run, so unpausing goes on from where it was.
const STARTED := "sound_registry_started"
## Player metadata: set_paused holds it, whatever the music switch says.
const HELD := "sound_registry_held"

## The backends: {id, label, make, available, owner}.
var backends: Array[Dictionary] = []
## Set by Game.
var game: Game
var _kinds := {}
## kind -> [[fn, owner], ...] in the order added.
var _listeners := {}
## Playing plugin sounds, oldest first; untyped, so a freed one is never cast.
var _players: Array = []
## Player instance id -> the plugin that played it.
var _player_owner := {}
## Owner to its notes, each [backend, channel, note], plus a serial if timed.
var _notes := {}
var _timer_serial := 0
## Playing or waiting plugin music (play_music), oldest first; untyped as above.
var _music: Array = []
var _song_player: AudioStreamPlayer
## The plugin whose menu_song filter gave _song_player's stream.
var _song_owner := ""


func _init() -> void:
	backends.append({"id": "ad", "label": "AdLib", "owner": "",
		"make": func(dir: String) -> SoundBackend: return Sound.new(dir, Sound.NATIVE, false, "ad"),
		"available": func() -> bool: return true})
	backends.append({"id": "mt", "label": "MT-32", "owner": "",
		"make": func(dir: String) -> SoundBackend: return Sound.new(dir, Sound.NATIVE, false, "mt"),
		"available": func() -> bool: return not Sound.mt32_roms().is_empty()})


## A sound card for the Options menu (keys in docs/plugins/sound.md); false,
## with a warning, without id or make or with a taken id.
func add_backend(backend: Dictionary, owner := "") -> bool:
	owner = PluginHost.owner_or(owner)
	var id: Variant = backend.get("id")
	if not (id is String) or str(id).is_empty() or not (backend.get("make") is Callable):
		push_warning("%sa sound backend needs an id (String) and make (Callable); not added." % PluginHost.tag(owner))
		return false
	if not find(id).is_empty():
		push_warning("%ssound backend %s is already there; not added." % [PluginHost.tag(owner), id])
		return false
	var entry := backend.duplicate()
	entry["label"] = str(backend.get("label", id))
	if not (entry.get("available") is Callable):
		entry["available"] = func() -> bool: return true
	entry["owner"] = owner
	backends.append(entry)
	return true


func find(id: String) -> Dictionary:
	for b in backends:
		if b["id"] == id:
			return b
	return {}


func available(id: String) -> bool:
	var b := find(id)
	return not b.is_empty() and bool((b["available"] as Callable).call())


func label(id: String) -> String:
	return str(find(id).get("label", "AdLib"))


## The next available backend after `current`, wrapping; "" when there is none.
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


func make(id: String, data_dir: String) -> SoundBackend:
	var b := find(id)
	if b.is_empty():
		return null
	var made: Variant = (b["make"] as Callable).call(data_dir)
	if made is SoundBackend:
		return made
	push_warning("%ssound backend %s made no SoundBackend." % [PluginHost.tag(b["owner"]), id])
	return null


## The game's own cards by the driver running: the MT-32 without its ROMs runs
## the AdLib's.
static func id_of(backend: SoundBackend, asked: String) -> String:
	if asked in GameSettings.CARDS and backend is Sound:
		return "mt" if (backend as Sound).driver == "mt15" else "ad"
	return asked


## A plugin's event kind, RaceState.SOUND_PLUGIN and up; a name keeps its
## number all launch.
func event_kind(event_name: String) -> int:
	if not _kinds.has(event_name):
		_kinds[event_name] = RaceState.SOUND_PLUGIN + _kinds.size()
	return _kinds[event_name]


## True for a number that event_kind gave.
func is_plugin_kind(kind: int) -> bool:
	return _kinds.values().has(kind)


func on_event(kind: int, fn: Callable, owner := "") -> void:
	if not _listeners.has(kind):
		_listeners[kind] = []
	_listeners[kind].append([fn, PluginHost.owner_or(owner)])


## After a card switch: the old card let go of its notes, so they and it go.
func card_switched() -> void:
	for k: String in _notes:
		_notes[k] = _notes[k].filter(func(n: Array) -> bool: return n[0] == game.sound)


## Event kinds stay: a name keeps its number all launch. Game puts its own
## card back when the owner's was on.
func remove_owner(owner: String) -> void:
	backends = backends.filter(func(b: Dictionary) -> bool: return b["owner"] != owner or str(b["owner"]).is_empty())
	for kind: int in _listeners.keys():
		_listeners[kind] = _listeners[kind].filter(func(l: Array) -> bool: return l[1] != owner)
		if _listeners[kind].is_empty():
			_listeners.erase(kind)
	for n: Array in _notes.get(owner, []):
		if game != null and game.sound == n[0]:
			(n[0] as Object).note_off(n[1], n[2])
	_notes.erase(owner)
	if _song_owner == owner:
		_song_owner = ""
	for p: Variant in _players + _music:
		if is_instance_valid(p) and _player_owner.get((p as Object).get_instance_id(), "") == owner:
			_end(p)


## `silent` while a replay is stopped or catching up, as the original's sound.
func after_tick(race: Race, silent: bool) -> void:
	if _listeners.is_empty() or silent:
		return
	for e: Array in race.state.sound_events:
		for listener: Array in _listeners.get(e[0], []):
			_call_as(listener, e)


## A plugin's own event, outside the tick, so it never reaches the race state.
func emit(event: Array) -> void:
	if event.is_empty():
		return
	for listener: Array in _listeners.get(event[0], []):
		_call_as(listener, event)


## Runs as the listener's plugin (PluginHost.acting), so what it registers or
## plays is that plugin's.
static func _call_as(listener: Array, event: Array) -> void:
	var fn: Callable = listener[0]
	if not fn.is_valid():
		return
	PluginHost.call_as(listener[1], fn, [event.duplicate()])


## A looping stream plays a copy, so stop_looping never touches the caller's.
## The player is freed when it ends; the calls below take it untyped for that.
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
	player.set_meta(STARTED, true)
	_players.append(player)
	owner = PluginHost.owner_or(owner)
	if owner != "":
		_player_owner[player.get_instance_id()] = owner
	return player


## Music follows the music switch, not the effects', and is outside VOICES.
## With the switch off it waits, paused; `ended` runs when it plays to its end.
func play_music(stream: AudioStream, volume_db := 0.0, ended := Callable(), owner := "") -> AudioStreamPlayer:
	if stream == null or game == null:
		return null
	var player := AudioStreamPlayer.new()
	player.stream = stream.duplicate() if _loops(stream) else stream
	player.volume_db = volume_db
	owner = PluginHost.owner_or(owner)
	player.finished.connect(_music_ended.bind(player, ended, owner))
	game.add_child(player)
	_music.append(player)
	if owner != "":
		_player_owner[player.get_instance_id()] = owner
	_run_or_hold(player)
	return player


func _music_ended(player: Variant, ended: Callable, owner: String) -> void:
	_end(player)
	if ended.is_valid():
		PluginHost.call_as(owner, ended)


func playing(player: Variant) -> bool:
	return alive(player) and (player as AudioStreamPlayer).playing


func stop(player: Variant, delay := 0.0) -> void:
	if not alive(player):
		return
	if delay > 0.0:
		_fade(player, delay, 0.0)
	else:
		_end(player)


## A sound or music held where it is, or let go on; the music switch leaves
## a held one held.
func set_paused(player: Variant, on: bool) -> void:
	if alive(player):
		(player as Node).set_meta(HELD, on)
		_run_or_hold(player)


## Plays unless held, or music with the music switch off; paused otherwise.
func _run_or_hold(player: AudioStreamPlayer) -> void:
	var run: bool = not player.get_meta(HELD, false) and not (player in _music and game.settings.music() == 0)
	if not run:
		player.stream_paused = player.get_meta(STARTED, false)
	elif player.get_meta(STARTED, false):
		player.stream_paused = false
	else:
		player.play()
		player.set_meta(STARTED, true)


## A sound's or music's volume; a fade under way goes on from it.
func set_volume(player: Variant, volume_db: float) -> void:
	if alive(player):
		(player as AudioStreamPlayer).volume_db = volume_db


## A later fade_out or delayed stop of the same player replaces this one.
func fade_out(player: Variant, seconds := 0.1, delay := 0.0) -> void:
	if alive(player):
		_fade(player, delay, maxf(seconds, 0.0))


## The sound plays on to the stream's end (a WAV's part after its loop end).
func stop_looping(player: Variant) -> void:
	if not alive(player) or not _loops((player as AudioStreamPlayer).stream):
		return
	var s := (player as AudioStreamPlayer).stream
	if s is AudioStreamWAV:
		(s as AudioStreamWAV).loop_mode = AudioStreamWAV.LOOP_DISABLED
	elif s is AudioStreamOggVorbis:
		(s as AudioStreamOggVorbis).loop = false
	elif s is AudioStreamMP3:
		(s as AudioStreamMP3).loop = false


func stop_all() -> void:
	for p: Variant in _players + _music:
		if is_instance_valid(p):
			_end(p)
	_players.clear()
	_music.clear()
	_player_owner.clear()


## True while `player` is a plugin sound or music that has not ended.
func alive(player: Variant) -> bool:
	return player != null and is_instance_valid(player) and (player in _players or player in _music) and not (player as AudioStreamPlayer).is_queued_for_deletion()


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


func _end(player: Variant) -> void:
	_players.erase(player)
	_music.erase(player)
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


## `effect` is audio_unk3's number; `car` 0 the player, 1 the opponent.
func play_effect(effect: int, car := 0) -> bool:
	return game != null and game.sound != null and game.settings.effects() != 0 and game.sound.play_effect(effect, car)


## AdLib: channel 0-8, instrument an 11-byte operator patch; MT-32: MIDI
## channel 0-15, instrument a program. Ends after `seconds` when above 0.
func note_on(channel: int, note: int, velocity := 100, instrument: Variant = null, seconds := 0.0, owner := "") -> bool:
	if game == null or game.sound == null or game.settings.effects() == 0:
		return false
	var backend := game.sound
	if not backend.note_on(channel, note, velocity, instrument):
		return false
	for k: String in _notes:  # a switched card let go of its notes already
		_notes[k] = _notes[k].filter(func(n: Array) -> bool: return n[0] == backend)
	var who := PluginHost.owner_or(owner)
	if not _notes.has(who):
		_notes[who] = []
	# a new note on this channel and note takes over from any owner's
	for k: String in _notes:
		_notes[k] = _notes[k].filter(func(n: Array) -> bool: return n[1] != channel or n[2] != note)
	var entry := [backend, channel, note]
	if seconds > 0.0:
		_timer_serial += 1
		var serial := _timer_serial
		entry.append(serial)
		var off := func() -> void:
			var list: Array = _notes.get(who, [])
			for i in list.size():
				if list[i].size() > 3 and list[i][3] == serial:
					list.remove_at(i)
					if game != null and game.sound == backend:
						backend.note_off(channel, note)
					return
		game.get_tree().create_timer(seconds).timeout.connect(off)
	_notes[who].append(entry)
	return true


func note_off(channel: int, note: int) -> void:
	for who: String in _notes:
		_notes[who] = _notes[who].filter(func(n: Array) -> bool: return n[1] != channel or n[2] != note)
	if game != null and game.sound != null:
		game.sound.note_off(channel, note)


## Ends `owner`'s note; a note that another owner took over plays on.
func note_off_owned(owner: String, channel: int, note: int) -> void:
	var list: Array = _notes.get(owner, [])
	var same := func(n: Array) -> bool: return n[1] == channel and n[2] == note
	var held := list.filter(same)
	if held.is_empty():
		return
	_notes[owner] = list.filter(func(n: Array) -> bool: return not same.call(n))
	if game != null and game.sound == held[0][0]:
		game.sound.note_off(channel, note)


## file_load_audiores through the menu_song hook: the card's song or a stream.
func play_song(names: PackedStringArray) -> void:
	stop_song()
	var wanted := {"song": names[0], "voice": names[1], "part": names[2], "stream": null, "volume_db": 0.0}
	var host := game.plugins if game != null else null
	var giver := ""
	if host != null and host.joined("menu_song"):
		var filtered := host.filter_hook_owner("menu_song", wanted.duplicate(), "stream")
		if filtered[0] is Dictionary:
			wanted.merge(filtered[0], true)  # a key it leaves out keeps its value
		giver = filtered[1]
	if wanted.get("stream") is AudioStream:
		_stop_card_song()  # a plugin switched on live replaces the card's song
		_song_player = AudioStreamPlayer.new()
		_song_player.stream = wanted["stream"]
		_song_player.volume_db = float(wanted["volume_db"])
		_song_player.finished.connect(_song_player.play)  # looped
		_song_owner = giver
		game.add_child(_song_player)
		if game.settings.music() != 0:
			_song_player.play()
		return
	if game.sound != null:
		game.sound.play_song(str(wanted["song"]), str(wanted["voice"]), str(wanted["part"]))


func _stop_card_song() -> void:
	if game.sound is Sound:
		game.sound.stop_song_now()  # no fade under the stream
	elif game.sound != null:
		game.sound.stop_song()


## audio_unload, and a race's start.
func stop_song() -> void:
	if _song_player != null:
		_song_player.queue_free()
		_song_player = null
	_song_owner = ""


## The plugin whose menu_song filter gave the playing song; "" for none.
func song_owner() -> String:
	return _song_owner


## The volume of a plugin's menu song stream while it plays.
func set_song_volume(volume_db: float) -> void:
	if _song_player != null:
		_song_player.volume_db = volume_db


## is_audioloaded for a plugin's song stream.
func song_playing() -> bool:
	return _song_player != null


func set_music(on: int) -> void:
	for p: Variant in _music:
		if is_instance_valid(p):
			_run_or_hold(p)
	if _song_player == null:
		return
	if on != 0 and not _song_player.playing:
		_song_player.play()
	elif on == 0:
		_song_player.stop()
