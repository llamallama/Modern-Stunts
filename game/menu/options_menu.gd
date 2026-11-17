class_name OptionsMenu
extends RefCounted
## run_option_menu (asmorig/seg000.asm): the screen cleared to colour 9 (word_407FA) with MISC's
## "gstu" and "gver" in shadowed text at rows 6 and 16, then MISC's "mop" as a kind 2 dialog, shown
## again after each pick until Done or Esc. Music (do_mof_restext) and Sound effects
## (do_sonsof_restext) switch audioflag2 and audioflag6 (Game.sound's audio_toggle_flag2/6; config "music"
## and "sound_effects" keep what they returned, 1 on)
## and say so for a moment ("mon"/"mof", "son"/"sof" as kind 4 dialogs); Exit to Dos
## (do_dos_restext) asks and quits on Yes.
## Load Replay: the .RPL file dialog (MAIN.RES "rep"; the folder in config "replay_dir", byte_3B85E,
## the name picked in "replay_name"),
## "Please Wait..." at row 0x96 and file_load_replay; run returns the ReplayFile (run_option_menu's 1)
## for the menus to play, else null.
## Greyed (a deviation, the user's rule): the controls (MISC "mid" and do_key/joy/mou_restext; arrow keys
## only) and the graphics levels (show_graphic_levels_menu; the game has no detail settings).
## Sound card (a deviation, the user's choice): a button after Sound effects, "Sound card: AdLib" or
## "Sound card: MT-32", switching Game.sound live (Game.switch_card) and starting the menu song again;
## greyed on AdLib without MT-32 ROMs (Sound.mt32_roms).

const BACK_COLOUR := 9  # word_407FA

## mop's buttons as show_dialog numbers them, with the sound card button (a deviation) inserted.
const CONTROLS := 0
const MUSIC := 1
const SOUND := 2
const CARD := 3
const REPLAY := 4
const GRAPHICS := 5
const DOS := 6
const DONE := 7
## Controls and Graphics greyed (a deviation); the selection starts on Music instead of Controls.
const GREYED := [1, 0, 0, 0, 0, 1, 0, 0]

var screen: MenuScreen
var menus: Menus


func _init(owner: Menus) -> void:
	menus = owner
	screen = owner.screen


func run(config: Dictionary) -> Variant:
	var misc := ResFile.load_file(screen.data_dir.path_join("MISC.PRE"))
	var video := screen.video
	video.reset_clip()
	video.clear(BACK_COLOUR)
	for line in [["gstu", 6], ["gver", 0x10]]:
		var text := _chunk_text(misc, line[0])
		Menus.draw_shadowed(video, screen.font, text, Dialog._trunc_half(320 - screen.font.text_width(text)), line[1], Dialog.DIALOG_FNT_COLOUR, 0)
	var initial := MUSIC
	while true:
		var greyed := GREYED.duplicate()
		greyed[CARD] = 1 if not _mt32() and Sound.mt32_roms().is_empty() else 0
		var pick := await Dialog.show(screen, 2, true, _with_card(Menus.text(misc, "mop")), -1, -1, Dialog.BORDER_COLOUR, greyed, initial)
		initial = MUSIC
		match pick:
			CARD:
				menus.game.switch_card("ad" if _mt32() else "mt", int(config["music"]), int(config["sound_effects"]))
				if menus.song.size() == 3:
					menus.game.sound.play_song(menus.song[0], menus.song[1], menus.song[2])
				initial = CARD
			MUSIC:
				config["music"] = menus.game.sound.toggle_music() if menus.game.sound != null else int(config["music"]) ^ 1
				await Dialog.show(screen, 4, true, Menus.text(menus.main_res, "mon" if int(config["music"]) != 0 else "mof"), -1, -1, Dialog.BORDER_COLOUR)
			SOUND:
				config["sound_effects"] = menus.game.sound.toggle_effects() if menus.game.sound != null else int(config["sound_effects"]) ^ 1
				await Dialog.show(screen, 4, true, Menus.text(menus.main_res, "son" if int(config["sound_effects"]) != 0 else "sof"), -1, -1, Dialog.BORDER_COLOUR)
			DOS:
				var r := await Dialog.show(screen, 2, true, Menus.text(menus.main_res, "dos"), -1, -1, Dialog.BORDER_COLOUR)
				if r == 1:
					menus.exit_to_dos()
					return null
			REPLAY:
				var picked := await FileSelect.run(screen, menus.main_res, str(config.get("replay_dir", "")), ".rpl", Menus.text(menus.main_res, "rep"))
				config["replay_dir"] = picked["path"]
				if picked["ok"]:
					config["replay_name"] = picked["name"]
					menus.waitflag = 0x96
					menus.show_waiting()
					await screen.frame()
					var replay := ReplayFile.load_file(FileSelect.file_path(screen.data_dir, str(picked["path"]), str(picked["name"]), ".rpl"))
					if replay != null:
						return replay
			_:
				return null  # Done, Esc
	return null


## The game's sound is the MT-32's.
func _mt32() -> bool:
	return menus.game.sound is Sound and (menus.game.sound as Sound).driver == "mt15"


## mop with the sound card button after its third one (Sound effects).
func _with_card(text: String) -> String:
	var at := -1
	for i in SOUND + 2:
		at = text.find("[", at + 1)
		if at < 0:
			return text
	return text.insert(at, "[Sound card: %s]" % ("MT-32" if _mt32() else "AdLib"))


## locate_shape_alt + copy_string: a resource chunk as text (up to its first 0).
static func _chunk_text(res: ResFile, id: String) -> String:
	if res == null:
		return ""
	var bytes: PackedByteArray = res.chunks.get(id, PackedByteArray())
	return bytes.get_string_from_ascii()
