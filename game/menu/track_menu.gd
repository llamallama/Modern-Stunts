class_name TrackMenu
extends RefCounted
## run_tracks_menu (asmorig/seg000.asm): the track's preview (TrackPreview), its name in quotes and,
## when its .HIG file has a time, "FASTEST TIME" with the best entry (print_highscore_entry: name,
## car, opponent, time) along the top, and TEDIT's three buttons along the bottom: Select Track (the
## file dialog, FileSelect, over the .TRK files), the track editor, and Main Menu. Left/Right or the
## mouse pick, Enter or Space presses, Esc leaves. A new track draws the menu again.
## The editor is the screen "track_editor" of Menus.screens (TrackEditor, which runs track_setup and
## load_tracks_menu_shapes); without it the button only redraws the menu, as the original does after it.

## trackmenu_buttons_* (dseg).
const BUTTONS_X1 := [16, 112, 208]
const BUTTONS_X2 := [112, 208, 304]
const BUTTONS_Y1 := [171, 171, 171]
const BUTTONS_Y2 := [197, 197, 197]
## draw_button's places for TEDIT's bmt, bet, bmm.
const BUTTON_LEFT := [0x11, 0x71, 0xD1]
const BUTTON_TEXTS := ["bmt", "bet", "bmm"]
## The best entry's columns (font_draw_text at y 0x1E).
const ENTRY_COLUMNS := [0x10, 0x78, 0xE0, 0x110]
## td11_highscores: 7 entries of 0x34 bytes; the time (a word, 0xFFFF for none) at 0x32.
const ENTRY_SIZE := 0x34
## print_highscore_entry sets framespersec to 20 for the time.
const HIGHSCORE_FPS := 20

var screen: MenuScreen
var menus: Menus
var _blink_time := 0
var _blink_colour := 0


func _init(owner: Menus) -> void:
	menus = owner
	screen = owner.screen


## `entry` is run_tracks_menu's argument: not 0 (Drive with a track that track_setup rejects) opens the
## editor first (loc_1156A), then the menu.
func run(config: Dictionary, entry := 0) -> void:
	var data := StuntsData.load_dir(screen.data_dir)
	var preview := TrackPreview.new(screen, data)
	screen.set_scene(preview.texture())
	var fontn := GameFont.load_file(screen.data_dir.path_join("FONTN.FNT"))
	var tedit := ResFile.load_file(screen.data_dir.path_join("TEDIT.PRE"))
	var leave := false
	if entry != 0:
		await _edit(config)
	while not leave:
		# loc_110ED
		var first_blit := 0xFF  # var_6
		var selected := 0  # var_16
		var drawn := 0xFF  # var_12
		menus.show_waiting()
		await screen.frame()
		menus.waitflag = 0x9B
		var wnd := Bitmap8.new()
		var track := _load_track(config)
		wnd.clear(MaterialColors.PALETTE_INDEX[16])  # skybox_grd_color
		wnd.set_clip(0, 320, 0, 200)
		preview.draw(wnd, track, screen.data_dir)
		var title := "'" + str(config["track"]) + "'"
		Menus.draw_shadowed(wnd, screen.font, title, _centre(screen.font, title), 6, Dialog.DIALOG_FNT_COLOUR, 0)
		var best := _best_entry(config)
		if not best.is_empty():
			var fastest := Menus.text(menus.main_res, "hs0")
			Menus.draw_shadowed(wnd, screen.font, fastest, _centre(screen.font, fastest), 0x12, Dialog.DIALOG_FNT_COLOUR, 0)
			for i in 4:
				wnd.text(fontn, best[i], ENTRY_COLUMNS[i], 0x1E, 0)
		for i in 3:
			CarMenu.draw_button(wnd, screen.font, Menus.text(tedit, BUTTON_TEXTS[i]) if tedit != null else "", BUTTON_LEFT[i], 0xAC, 0x5E, 0x18, CarMenu.LIGHT, CarMenu.DARK, CarMenu.FACE, 0)
		_blink_time = 0
		_blink_colour = 0
		while true:
			if drawn != selected:
				drawn = selected
				await screen.blit_to_video(wnd, first_blit)
				first_blit = -2
				_blink_time = 0  # sub_29772
				_blink_colour = 0
				menus.idle_counter = 0
			var delta := _blink_frame(selected)
			await screen.frame()
			preview.layout(screen)
			menus.idle_counter += delta
			if menus.idle_counter > Menus.IDLE_TICKS:
				menus.idle_counter = 0
				menus.idle_expired += 1
			var key := screen.input_checking(delta)
			var hit := screen.hit_test(3, BUTTONS_X1, BUTTONS_X2, BUTTONS_Y1, BUTTONS_Y2)
			if hit != -1:
				selected = hit
			if menus.idle_expired != 0:
				selected = 2  # loc_11457: Main Menu, as if Enter was pressed
				key = MenuScreen.KEY_ENTER_CODE
			if key == 0:
				continue
			match key:
				MenuScreen.KEY_LEFT_CODE:
					selected = 2 if selected == 0 else selected - 1
					continue
				MenuScreen.KEY_RIGHT_CODE:
					selected = 0 if selected >= 2 else selected + 1
					continue
				MenuScreen.KEY_ESC_CODE:
					selected = 0xFF
				MenuScreen.KEY_ENTER_CODE, MenuScreen.KEY_SPACE_CODE:
					pass
				_:
					continue
			if selected == 0:
				var picked := await FileSelect.run(screen, menus.main_res, str(config["track_dir"]), ".trk", Menus.text(menus.main_res, "trk"))
				config["track_dir"] = picked["path"]
				var file := FileSelect.file_path(screen.data_dir, str(picked["path"]), str(picked["name"]), ".trk") if picked["ok"] else ""
				# a track whose .TRX needs plugin pieces that are not here is not taken (not in the original)
				var refused := false
				if file != "":
					refused = await menus.track_refused(Track.load_file(file))
				if picked["ok"] and not refused:
					config["track"] = picked["name"]
					config.erase("track_data")  # a replay's track (Menus.take_replay) no longer
					config["track_file"] = file
					break
				drawn = 0xFF
			elif selected == 1:
				await _edit(config)
				break
			else:
				leave = true
				break
	screen.set_scene(null)
	preview.free_nodes()


## loc_1156A: check_input, show_waiting, track_setup and load_tracks_menu_shapes (the editor).
func _edit(config: Dictionary) -> void:
	await screen.check_input()
	menus.show_waiting()
	await screen.frame()
	menus.waitflag = 0x82
	if menus.screens.has("track_editor"):
		await menus.open("track_editor", config)


## td14/td15: the config's track, a replay's (Menus.take_replay) or from the file it was picked from
## (an empty one if it cannot be read).
func _load_track(config: Dictionary) -> Track:
	if config.get("track_data") is Track:
		return config["track_data"]
	var path := Menus.track_file(screen.data_dir, config)
	var track: Track = Track.load_file(path) if path != "" else null
	if track == null:
		track = Track.new()
		track.items.resize(Track.SIZE * Track.SIZE)
		track.terrain.resize(Track.SIZE * Track.SIZE)
	return track


## highscore_write_a(0) (the track's .HIG into td11_highscores) and print_highscore_entry(0): the
## best entry's four columns, or [] when the file is missing or has no time.
func _best_entry(config: Dictionary) -> PackedStringArray:
	var path := FileSelect.file_path(screen.data_dir, str(config["track_dir"]), str(config["track"]), ".hig")
	if path == "":
		return PackedStringArray()
	var bytes := FileAccess.get_file_as_bytes(path)
	if bytes.size() < 7 * ENTRY_SIZE:
		return PackedStringArray()
	var e := bytes.slice(0, ENTRY_SIZE)
	var time := e.decode_u16(0x32)
	if time == 0xFFFF:
		return PackedStringArray()
	var opponent := _cstr(e, 0x2A)
	if e[0x29] == 1:
		opponent = "(" + opponent + ")"
	return PackedStringArray([_cstr(e, 0), _cstr(e, 0x11), opponent, GameFont.format_time(time, HIGHSCORE_FPS, true)])


## The C string at `offset` (strcpy: up to the first 0, through the following fields if need be).
static func _cstr(b: PackedByteArray, offset: int) -> String:
	var end := offset
	while end < b.size() and b[end] != 0:
		end += 1
	return b.slice(offset, end).get_string_from_ascii()


static func _centre(font: GameFont, s: String) -> int:
	return Dialog._trunc_half(320 - font.text_width(s))


## mouse_timer_sprite_unk on the track menu's buttons.
func _blink_frame(selected: int) -> int:
	var delta := screen.timer_get_delta()
	_blink_time += delta
	while _blink_time > 60:
		_blink_time -= 60
	var colour := Menus.FRAME_COLOUR_A if _blink_time > 30 else Menus.FRAME_COLOUR_B
	if _blink_colour != colour:
		_blink_colour = colour
		screen.video.frame(BUTTONS_X1[selected], BUTTONS_Y1[selected], BUTTONS_X2[selected], BUTTONS_Y2[selected], colour)
	return delta
