extends StuntsPlugin
## Jukebox plugin: MP3 and Ogg files in the data folder's menus/ replace the
## menu songs by name; radio/ plays in file-name order in races.

## The menu song's part -> the file name that replaces it.
const MENU_FILES := {"TITL": "title", "SLCT": "menu", "VICT": "victory", "OVER": "gameover"}
const EXTENSIONS := ["mp3", "ogg"]
const ACTIONS := {
	"jukebox.next": {"label": "Radio: next track", "keys": ["N"], "pad": ["right_stick_right"], "cosmetic": true},
	"jukebox.previous": {"label": "Radio: track before", "keys": ["B"], "pad": ["right_stick_left"], "cosmetic": true},
}

var _player: AudioStreamPlayer
## The radio's last track's path.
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
	if data_dir().is_empty():
		fail("there is no data folder for the music")
		return
	for sub in ["menus", "radio"]:
		DirAccess.make_dir_recursive_absolute(_folder(sub))
	for action: String in ACTIONS:
		if not game.input.add_action(action, ACTIONS[action]):
			fail("the action %s is taken" % action)
			return


func _menu_song(song: Dictionary) -> Dictionary:
	_stop_radio()
	var file := _menu_file(str(MENU_FILES.get(str(song["part"]), "")))
	var stream: AudioStream = load_sound(file) if file != "" else null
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
	_play(0 if _last in _music_in(_folder("radio")) else 1)


func _race_resume(_race: Dictionary) -> void:
	_start_radio()


func _replay_start(race: Dictionary) -> void:
	if not race.get("demo", false):
		_start_radio()


func _race_pause(pause: Dictionary) -> void:
	_held = bool(pause["paused"])
	game.sounds.set_paused(_player, _held)


func _action_pressed(action: String) -> void:
	if not _on:
		return
	if action == "jukebox.next":
		_play(1)
	elif action == "jukebox.previous":
		_play(-1)


func _start_radio() -> void:
	_on = true
	if _player == null:
		_play(1)


func _stop_radio() -> void:
	_on = false
	_held = false
	if _player != null:
		game.sounds.stop(_player)
		_player = null


## The track `step` places on, wrapping; a file that does not load is passed.
func _play(step: int) -> void:
	if _player != null:
		game.sounds.stop(_player)
		_player = null
	var tracks := _order(_music_in(_folder("radio")))
	var at := tracks.find(_last)
	for i in tracks.size():
		at += step
		if at >= tracks.size() and get_option("order") == "Random":
			tracks = _deal(tracks)
		at = posmod(at, tracks.size())
		_last = tracks[at]
		var stream := load_sound(_last)
		if stream != null:
			_player = game.sounds.play_music(stream, _volume_db("radio_volume"), _ended)
			game.sounds.set_paused(_player, _held)
			return


func _option_changed(plugin_id: String, key: String, _value: Variant) -> void:
	if plugin_id != info.id:
		return
	if key == "menu_volume" and _song_ours:
		game.sounds.set_song_volume(_volume_db(key))
	elif key == "radio_volume":
		game.sounds.set_volume(_player, _volume_db(key))


## The files in the order option's order: by name, or the deck's.
func _order(files: PackedStringArray) -> PackedStringArray:
	if get_option("order") != "Random":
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
	return maxf(linear_to_db(int(get_option(key)) / 100.0), -80.0)


func _ended() -> void:
	_player = null
	if _on:
		_play(1)


func _folder(sub: String) -> String:
	return data_dir().path_join(sub)


## The menus/ file named `base`, in any case; "" when there is none.
func _menu_file(base: String) -> String:
	if base == "":
		return ""
	for file in _music_in(_folder("menus")):
		if file.get_file().get_basename().to_lower() == base:
			return file
	return ""


## The folder's MP3 and Ogg files, sorted by name as people number them.
func _music_in(folder: String) -> PackedStringArray:
	var names := Array(DirAccess.get_files_at(folder)).filter(
		func(f: String) -> bool: return f.get_extension().to_lower() in EXTENSIONS)
	names.sort_custom(func(a: String, b: String) -> bool: return a.naturalnocasecmp_to(b) < 0)
	return PackedStringArray(names.map(func(f: String) -> String: return folder.path_join(f)))
