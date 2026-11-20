extends StuntsPlugin
## Quiet intro plugin: SKIDTITL.KMS's stuck note-on DF 7B 79 (note 123, the
## MT-32 whine) becomes a note-off; _menu_song makes the host replay the song.

const SONG := "SKIDTITL.KMS"
const EVENT := [0xDF, 0x7B, 0x79]


func _plugin_loaded() -> void:
	var song := game_file(SONG)
	var at := -1
	var count := 0
	for i in song.size() - 2:
		if song[i] == EVENT[0] and song[i + 1] == EVENT[1] and song[i + 2] == EVENT[2]:
			at = i
			count += 1
	if count != 1:
		log_warning("%s has %d of the whine's event (DF 7B 79), not one: left as it is." % [SONG, count])
		return
	song[at + 2] = 0
	add_file(SONG, song)


func _menu_song(song: Dictionary) -> Dictionary:
	return song
