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
## Events (event_kind, on_event): RaceState.sound_events holds the sounds of each tick, the original's
## kinds (SOUND_CRASH, SOUND_HIT) in the original's order; a plugin's sim code appends its own events
## after them, [kind, car, ...], with kinds from event_kind(name) (RaceState.SOUND_PLUGIN and up),
## which the original's sound passes over. After each tick (TrackView) every event goes to the
## listeners of its kind, fn(event: Array), the original's kinds too (to hear a crash, say); not while
## a replay is stopped or catching up (is_in_replay), as the original's sound.
## Mixing (play, play_effect): a plugin's sound over the race's or the menus': an AudioStream (from
## StuntsPlugin.load_sound) on its own player, while the sound effects are on; or one of the original's
## sound effects (audio_unk3's number, as a car's hit or landing plays it) on a car's voice of the
## current card (SoundBackend.play_effect: during a race, the AdLib or the MT-32 as chosen).
## Menu songs (play_song, the menu_song FILTER hook): Menus.file_load_audiores's song file, voice file
## and part go through the hook as a Dictionary {song, voice, part, stream}; a plugin changes the names
## (other files of the game folder) or sets stream to an AudioStream, which then plays looped on the
## music switch in the card's place until audio_unload.

## At most this many plugin sounds at once; the oldest stops for a new one.
const VOICES := 16

## The backends: {id, label, make, available, owner}.
var backends: Array[Dictionary] = []
## Set by Game: the plugins (the menu_song hook) and the program (its sound and settings).
var host: PluginHost
var game: Game
var _kinds := {}
## kind -> [[fn, owner], ...] in the order added.
var _listeners := {}
var _players: Array[AudioStreamPlayer] = []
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
	entry["owner"] = owner
	backends.append(entry)
	return true


## Backend `id`'s entry, {} when there is none.
func find(id: String) -> Dictionary:
	for b in backends:
		if b["id"] == id:
			return b
	return {}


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


## The id of `backend`, made for `asked`: the game's own Sound by the driver it runs (the MT-32 without
## its ROMs runs the AdLib's), a plugin's as asked.
static func id_of(backend: SoundBackend, asked: String) -> String:
	if backend is Sound:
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
	_listeners[kind].append([fn, owner])


## TrackView after a tick: the tick's events to their listeners, unless `silent` (is_in_replay).
func after_tick(race: Race, silent: bool) -> void:
	if _listeners.is_empty() or silent:
		return
	for e: Array in race.state.sound_events:
		for listener: Array in _listeners.get(e[0], []):
			var fn: Callable = listener[0]
			if fn.is_valid():
				fn.call(e.duplicate())


## `stream` played over the game's sound at `volume_db` and `pitch`, while the sound effects are on;
## its player (freed when it ends), null when it does not play.
func play(stream: AudioStream, volume_db := 0.0, pitch := 1.0) -> AudioStreamPlayer:
	if stream == null or game == null or game.settings.effects() == 0:
		return null
	_players = _players.filter(func(p: AudioStreamPlayer) -> bool: return is_instance_valid(p))
	if _players.size() >= VOICES:
		_players[0].queue_free()
		_players.remove_at(0)
	var player := AudioStreamPlayer.new()
	player.stream = stream
	player.volume_db = volume_db
	player.pitch_scale = pitch
	player.finished.connect(player.queue_free)
	game.add_child(player)
	player.play()
	_players.append(player)
	return player


## The original's sound effect `effect` (audio_unk3's number) on car `car`'s voice (0 the player, 1
## the opponent) of the current card; false when it cannot play (no race, a replay stopped).
func play_effect(effect: int, car := 0) -> bool:
	return game != null and game.sound != null and game.sound.play_effect(effect, car)


## file_load_audiores through the menu_song hook: the card's song, or a plugin's stream instead.
func play_song(names: PackedStringArray) -> void:
	stop_song()
	var wanted := {"song": names[0], "voice": names[1], "part": names[2], "stream": null}
	if host != null and host.joined("menu_song"):
		wanted = host.filter_hook("menu_song", wanted)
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
