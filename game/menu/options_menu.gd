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
## Controls (a deviation): the Controls pages (ControlsMenu, screen "controls": every action's keys,
## and what plugins add there) in place of MISC "mid" and do_key/joy/mou_restext. Graphics (a
## deviation): the Graphics page (GraphicsMenu, screen "graphics": Fullscreen on / off) in place of
## the graphics levels (show_graphic_levels_menu; the game has no detail settings); greyed without it.
## The selection starts on Controls, as the original's (on Music while Controls is greyed: without
## the "controls" screen).
## Sound card (a deviation, the user's choice): a button after Sound effects, "Sound card: AdLib" or
## "Sound card: MT-32", switching Game.sound live (Game.switch_card) and starting the menu song again;
## greyed on AdLib without MT-32 ROMs (Sound.mt32_roms). The cards are Game.sounds' backends, which
## plugins add to: the button goes to the next one there (SoundRegistry.next_backend), greyed when none.
## A mop button with a "label" shows it in place of mop's (Controls for "Driving input device",
## Graphics for "Set graphic level", which sits under Controls).
## Music, Sound effects and the card are kept in user://settings.cfg (Game.settings).
## The buttons are Menus.options_shown: Menus.options_buttons, which plugins add to, with only the first
## Menus.OPTIONS_CAP plugin buttons (the rest in the Extras menu, Menus.extras_entries, so the box never
## leaves the screen); when any plugin is found Plugins (PluginsPage, screen "plugins"; not in the
## original) sits just above Done, and the box keeps the top of the original's box. With the
## original's buttons alone the menu is as above.

const BACK_COLOUR := 9  # word_407FA

var screen: MenuScreen
var menus: Menus


func _init(owner: Menus) -> void:
	menus = owner
	screen = owner.screen


func run(config: Dictionary) -> Variant:
	var misc := ResFile.load_file(screen.data_dir.path_join("MISC.PRE"))
	var mop := Menus.text(misc, "mop")
	_draw_back(misc)
	var initial := -1
	while true:
		# the buttons of Menus.options_shown that are there, as show_dialog numbers them
		var shown: Array[Dictionary] = []
		var text := _text(mop, shown)
		var greyed := []
		for button in shown:
			greyed.append(1 if _greyed(button) else 0)
		if initial < 0:
			# show_dialog's 0, Controls; Music while Controls is greyed (a deviation)
			var controls := _index(shown, "controls")
			initial = controls if controls >= 0 and greyed[controls] == 0 else maxi(_index(shown, "music"), 0)
		elif initial >= greyed.size() or greyed[initial] != 0:
			initial = greyed.find(0)  # a plugin button greyed by its own run: not left focused
		var pick := await Dialog.show(screen, 2, true, text, -1, _top(text, mop), Dialog.BORDER_COLOUR, greyed, initial)
		initial = -1
		var button: Dictionary = shown[pick] if pick >= 0 and pick < shown.size() else {}
		if button.get("run") is Callable:
			var result: Variant = await menus.entry_run(button, "run", [self, config])
			if result != null:
				return result
			_draw_back(misc)
			initial = pick
			continue
		match button.get("id", ""):
			"card":
				var next := menus.game.sounds.next_backend(menus.game.sound_card)
				if next != "":
					menus.game.switch_card(next, int(config["music"]), int(config["sound_effects"]))
					menus.game.settings.set_sound_card(menus.game.sound_card)
					if menus.song.size() == 3:
						menus.game.sounds.play_song(menus.song)
				initial = pick
			"music":
				config["music"] = menus.game.sound.toggle_music() if menus.game.sound != null else int(config["music"]) ^ 1
				menus.game.settings.set_music(int(config["music"]))
				menus.game.sounds.set_music(int(config["music"]))
				await Dialog.show(screen, 4, true, Menus.text(menus.main_res, "mon" if int(config["music"]) != 0 else "mof"), -1, -1, Dialog.BORDER_COLOUR)
			"sound":
				config["sound_effects"] = menus.game.sound.toggle_effects() if menus.game.sound != null else int(config["sound_effects"]) ^ 1
				menus.game.settings.set_effects(int(config["sound_effects"]))
				await Dialog.show(screen, 4, true, Menus.text(menus.main_res, "son" if int(config["sound_effects"]) != 0 else "sof"), -1, -1, Dialog.BORDER_COLOUR)
			"dos":
				var r := await Dialog.show(screen, 2, true, Menus.text(menus.main_res, "dos"), -1, -1, Dialog.BORDER_COLOUR)
				if r == 1:
					menus.exit_to_dos()
					return null
			"replay":
				var picked := await FileSelect.run(screen, menus.main_res, str(config.get("replay_dir", "")), ".rpl", Menus.text(menus.main_res, "rep"))
				config["replay_dir"] = picked["path"]
				if picked["ok"]:
					config["replay_name"] = picked["name"]
					menus.waitflag = 0x96
					menus.show_waiting()
					await screen.frame()
					var replay := ReplayFile.load_file(FileSelect.file_path(screen.data_dir, str(picked["path"]), str(picked["name"]), ".rpl"))
					if replay != null and not replay.plugin_problem(menus.game.plugins if menus.game != null else null).is_empty():
						_draw_back(misc)  # "Please Wait..." gone before the refusal (not in the original, which has none)
						await menus.replay_refused(replay)
						_draw_back(misc)
					elif replay != null:
						return replay
			"controls", "graphics":
				if menus.screens.has(button["id"]):
					var result: Variant = await menus.open(button["id"], config)
					if result != null:
						return result
				_draw_back(misc)
				initial = pick
			"plugins":
				if menus.screens.has("plugins"):
					await menus.open("plugins", config)
				_draw_back(misc)
				initial = pick
			"done", "":
				return null  # Done, Esc
			_:
				initial = pick  # a plugin's button without a run (greyed): nothing
	return null


## The screen cleared to BACK_COLOUR, MISC's "gstu" and "gver" shadowed at rows 6 and 16.
func _draw_back(misc: ResFile) -> void:
	var video := screen.video
	video.reset_clip()
	video.clear(BACK_COLOUR)
	for line in [["gstu", 6], ["gver", 0x10]]:
		var text := _chunk_text(misc, line[0])
		Menus.draw_shadowed(video, screen.font, text, Dialog._trunc_half(320 - screen.font.text_width(text)), line[1], Dialog.DIALOG_FNT_COLOUR, 0)


## The dialog's text: mop's text up to its first button, then each of Menus.options_shown (those
## there are appended to `shown`): mop's own by index, the sound card's, the Plugins button, a
## plugin's label. With the original's buttons alone it is _with_card's text.
func _text(mop: String, shown: Array[Dictionary]) -> String:
	var parts := mop.split("[")
	var out := parts[0]
	var segments := PackedStringArray()
	for i in range(1, parts.size()):
		segments.append("[" + parts[i])
	var buttons := menus.options_shown()
	for i in buttons.size():
		var button: Dictionary = buttons[i]
		var segment := ""
		if button.has("mop"):
			var k := int(button["mop"])
			if k < 0 or k >= segments.size():
				continue
			segment = segments[k]
			if button.has("label"):  # the game's own name for it (Graphics)
				segment = "[" + str(button["label"]) + segment.substr(segment.find("]"))
			# mop's last button followed by another: its line ended
			if k == segments.size() - 1 and i < buttons.size() - 1 and not (segment.ends_with("]") or segment.ends_with("}")):
				segment += "]"
		elif button.get("id", "") == "card" and not button.has("label"):
			segment = "[Sound card: %s]" % _card_label()
		elif button.get("id", "") == "plugins" and not button.has("label"):
			segment = "[Plugins]"
		else:
			var label: Variant = button.get("label", "")
			segment = "[%s]" % PluginsPage.fit(screen.font, str(menus.entry_call(button, "label") if label is Callable else label))
		shown.append(button)
		out += segment
	return out


## The dialog's top: centred (show_dialog's -1), except that with buttons other than the original's
## the box keeps their box's top, so those stay where they are (centred if it would not fit).
func _top(text: String, mop: String) -> int:
	var plain := _with_card(mop)
	if text == plain:
		return -1
	var y := Dialog._trunc_half(200 - Dialog.box_height(screen.font, plain))
	return y if y + Dialog.box_height(screen.font, text) + 8 <= 200 else -1


## A button greyed: as it says, the sound card's on AdLib without MT-32 ROMs, and a plugin's one
## without a run Callable always.
func _greyed(button: Dictionary) -> bool:
	if button.get("id", "") in ["controls", "graphics"] and not button.has("greyed"):
		return not menus.screens.has(button["id"])
	if button.get("id", "") == "card" and not button.has("greyed"):
		return menus.game.sounds.next_backend(menus.game.sound_card) == ""
	if not _core(button) and not (button.get("run") is Callable):
		return true
	var greyed: Variant = button.get("greyed", false)
	return bool(menus.entry_call(button, "greyed")) if greyed is Callable else bool(greyed)


## One of the game's own buttons (mop's, the sound card's, Plugins), which need no run.
static func _core(button: Dictionary) -> bool:
	return button.has("mop") or button.get("id", "") in ["card", "plugins"]


static func _index(buttons: Array[Dictionary], id: String) -> int:
	for i in buttons.size():
		if buttons[i].get("id", "") == id:
			return i
	return -1


## The sound card's label: "AdLib", "MT-32" or a plugin's.
func _card_label() -> String:
	return menus.game.sounds.label(menus.game.sound_card)


## mop with the sound card button after its third one (Sound effects): the original's buttons' text.
func _with_card(text: String) -> String:
	var at := -1
	for i in 4:
		at = text.find("[", at + 1)
		if at < 0:
			return text
	return text.insert(at, "[Sound card: %s]" % _card_label())


## locate_shape_alt + copy_string: a resource chunk as text (up to its first 0).
static func _chunk_text(res: ResFile, id: String) -> String:
	if res == null:
		return ""
	var bytes: PackedByteArray = res.chunks.get(id, PackedByteArray())
	return bytes.get_string_from_ascii()
