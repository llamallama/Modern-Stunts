extends StuntsPlugin
## The quiet intro plugin (res://plugins/quiet_intro/, off until switched on: plugin.cfg's default_on;
## not in the original): the title song without its whine on the MT-32. No flags or env vars, no options.
## SKIDTITL.KMS's channel-2 track (program 30) starts with the event DF 7B 79, which MT15.DRV sends as
## the note-on 92 7B 79: MIDI note 123 (a tone near 10.1 kHz) at velocity 121, never let go while the
## song plays. The plugin gives the game files (add_file) a copy of the game folder's SKIDTITL.KMS with
## that event's last byte 0, so the driver sends 92 7B 00, a note-off; every other MIDI byte of the song
## stays the same, and the AdLib's port writes are the same with or without it. A SKIDTITL.KMS without
## exactly one DF 7B 79 is left alone (a warning). Its _menu_song passes the song through unchanged:
## with that hook the host plays the menu song again when the plugin is switched on or off, so the
## change is heard at once.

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
