class_name OptionsMenu
extends RefCounted
## run_option_menu (seg000.asm): the "mop" dialog over the gstu/gver screen;
## Controls, Graphics, Sound card, plugin buttons and Plugins are deviations.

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
						_draw_back(misc)  # "Please Wait..." gone first (not in the original)
						if not await menus.replay_refused(replay):
							return replay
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


## Cleared to BACK_COLOUR, MISC's "gstu" and "gver" shadowed at rows 6 and 16.
func _draw_back(misc: ResFile) -> void:
	var video := screen.video
	video.reset_clip()
	video.clear(BACK_COLOUR)
	for line in [["gstu", 6], ["gver", 0x10]]:
		var text := _chunk_text(misc, line[0])
		Menus.draw_shadowed(video, screen.font, text, Dialog._trunc_half(320 - screen.font.text_width(text)), line[1], Dialog.DIALOG_FNT_COLOUR, 0)


## The dialog's text: mop's up to its first button, then each shown button
## (appended to `shown`); the original's buttons alone give _with_card's text.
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


## The dialog's top: centred, but with non-original buttons the original box's
## top, so those stay put (centred if the box would not fit).
func _top(text: String, mop: String) -> int:
	var plain := _with_card(mop)
	if text == plain:
		return -1
	var y := Dialog._trunc_half(200 - Dialog.box_height(screen.font, plain))
	return y if y + Dialog.box_height(screen.font, text) + 8 <= 200 else -1


## Greyed: Controls/Graphics without their screen, the card with no other
## backend, a plugin's button without a run Callable, else its "greyed".
func _greyed(button: Dictionary) -> bool:
	if button.get("id", "") in ["controls", "graphics"] and not button.has("greyed"):
		return not menus.screens.has(button["id"])
	if button.get("id", "") == "card" and not button.has("greyed"):
		return menus.game.sounds.next_backend(menus.game.sound_card) == ""
	if not _core(button) and not (button.get("run") is Callable):
		return true
	var greyed: Variant = button.get("greyed", false)
	return bool(menus.entry_call(button, "greyed")) if greyed is Callable else bool(greyed)


## The game's own buttons (mop's, the sound card's, Plugins) need no run.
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


## mop with the sound card button after its third (Sound effects).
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
