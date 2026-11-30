extends StuntsPlugin
## Jukebox plugin: MP3 and Ogg files in menus/ replace the menu songs by name;
## radio/, else samples/, plays one looped track a race. Data folder first.

## The menu song's part -> the file name that replaces it.
const MENU_FILES := {"TITL": "title", "SLCT": "menu", "VICT": "victory", "OVER": "gameover"}
const EXTENSIONS := ["mp3", "ogg"]
const ACTIONS := {
	"jukebox.next": {"label": "Radio: next track", "keys": ["N"], "pad": ["right_stick_right"], "cosmetic": true},
	"jukebox.previous": {"label": "Radio: track before", "keys": ["B"], "pad": ["right_stick_left"], "cosmetic": true},
}

## The radio's sound handle, -1 for none.
var _radio := -1
## The radio's last track's file name.
var _last := ""
## The Random order: the folder's files shuffled, dealt out before a new deal.
var _deck := PackedStringArray()
## True from a race's start until a menu song.
var _on := false
## True while the race stands still (race_pause); a new track starts held.
var _held := false
## True while the menu song is one of the files in menus/.
var _song_ours := false


func _plugin_loaded() -> void:
	for sub in ["menus", "radio"]:
		if not files.make_folder(sub):
			fail("there is no data folder for the music")
			return
	for action_id: String in ACTIONS:
		if not input.add_action(action_id, ACTIONS[action_id]):
			fail("the action %s is taken" % action_id)
			return


func _menu_song(song: Dictionary) -> Dictionary:
	_stop_radio()
	var base := str(MENU_FILES.get(str(song["part"]), ""))
	var stream: AudioStream = null
	for where: int in [FilesApi.DATA, FilesApi.OWN]:
		var file := _menu_file(base, where)
		stream = files.load_sound(file, where) if file != "" else null
		if stream != null:
			break
	_song_ours = stream != null
	if stream == null:
		return song
	var out := song.duplicate()
	out["stream"] = stream
	out["volume_db"] = _volume_db("menu_volume")
	return out


func _race_start(_race: Dictionary) -> void:
	_start_radio()


## Re-Start Driving plays the radio's track again from its start.
func _race_restart(_race: Dictionary) -> void:
	_on = true
	_play(0 if _last in _radio_source()["tracks"] else 1)


func _race_resume(_race: Dictionary) -> void:
	_start_radio()


func _replay_start(race: Dictionary) -> void:
	if not race.get("demo", false):
		_start_radio()


func _race_pause(pause: Dictionary) -> void:
	_held = bool(pause["paused"])
	sound.set_paused(_radio, _held)


func _action_pressed(action_id: String) -> void:
	if not _on:
		return
	if action_id == "jukebox.next":
		_play(1)
	elif action_id == "jukebox.previous":
		_play(-1)


func _start_radio() -> void:
	_on = true
	if _radio == -1:
		_play(1)


func _stop_radio() -> void:
	_on = false
	_held = false
	sound.stop(_radio)
	_radio = -1


## The track `step` places on, wrapping; a file that does not load is passed.
func _play(step: int) -> void:
	sound.stop(_radio)
	_radio = -1
	var source := _radio_source()
	var tracks := _order(source["tracks"])
	var at := tracks.find(_last)
	for i in tracks.size():
		at += step
		if at >= tracks.size() and settings.value("order") == "Random":
			tracks = _deal(tracks)
		at = posmod(at, tracks.size())
		_last = tracks[at]
		var stream := files.load_sound(_last, source["where"], true)
		if stream != null:
			_radio = sound.play_music(stream, _volume_db("radio_volume"))
			sound.set_paused(_radio, _held)
			return


func _setting_changed(key: String, _value: Variant) -> void:
	if key == "menu_volume" and _song_ours:
		sound.set_song_volume(_volume_db(key))
	elif key == "radio_volume":
		sound.set_volume(_radio, _volume_db(key))


## The files in the order option's order: by name, or the deck's.
func _order(files: PackedStringArray) -> PackedStringArray:
	if settings.value("order") != "Random":
		return files
	var sorted := _deck.duplicate()
	sorted.sort()
	var wanted := files.duplicate()
	wanted.sort()
	return _deck if sorted == wanted else _deal(files)


## A new shuffle of `files`, which does not start with the last track.
func _deal(files: PackedStringArray) -> PackedStringArray:
	var cards := Array(files)
	cards.shuffle()
	if cards.size() > 1 and cards[0] == _last:
		cards.push_back(cards.pop_front())
	_deck = PackedStringArray(cards)
	return _deck


## A volume option's percent in decibels; 0% is -80 dB, silent.
func _volume_db(key: String) -> float:
	return maxf(linear_to_db(int(settings.value(key)) / 100.0), -80.0)


## The menus/ file of `where` named `base`, in any case; "" when there is none.
func _menu_file(base: String, where: int) -> String:
	if base == "":
		return ""
	for file in _music_in("menus", where):
		if file.get_file().get_basename().to_lower() == base:
			return file
	return ""


## The radio's "tracks" and their "where": the data folder's radio/ while it
## holds music, else the plugin's own samples/.
func _radio_source() -> Dictionary:
	var tracks := _music_in("radio", FilesApi.DATA)
	if not tracks.is_empty():
		return {"where": FilesApi.DATA, "tracks": tracks}
	return {"where": FilesApi.OWN, "tracks": _music_in("samples", FilesApi.OWN)}


## The MP3 and Ogg files in `folder` of `where`, sorted as people number them.
func _music_in(folder: String, where: int) -> PackedStringArray:
	var names := Array(files.list(folder, where)).filter(
		func(f: String) -> bool: return f.get_extension().to_lower() in EXTENSIONS)
	names.sort_custom(func(a: String, b: String) -> bool: return a.naturalnocasecmp_to(b) < 0)
	return PackedStringArray(names.map(func(f: String) -> String: return folder.path_join(f)))
