class_name EvalScreen
extends RefCounted
## end_hiscore (asmorig/seg000.asm), the evaluation after a race: two panels; in the lower one the
## race's statistics as update_crash_state last copied them (RaceState.stats: elapsed time or DNF,
## penalty, the opponent's time, average, impact and top speed, jumps), outlined and centred from row
## 0x6B. The upper one shows, with an opponent, its win or lose animation (OPPnWIN/OPPnLOSE.PVS
## frames in the order of OPPn's "winn"/"lose", one every 30 ticks) in a bevelled frame and what it
## says (OPPn's v/d texts, picked at random, word-wrapped in FONTN), else the track's high score
## table. A time better than the table's last asks for a name (enter_hiscore) and goes in the .HIG
## file, unless the track on disk differs from the one raced ("High score table is unavailable!") or a
## sim plugin is on (PluginHost.any_sim_plugin_on: never a .HIG entry; not in the original). A second
## player's race (CarSim.human; not in the original): the player's statistics in the upper panel and the
## second player's in the lower (RaceState's o_ counts), no driver's animation or words, no table.
## The buttons View High/View Eval (switch the upper panel; only with an opponent and a table),
## View Replay, Drive (Race with an opponent) and Main Menu, picked with Left/Right or the mouse.
## run returns end_hiscore's value: 0 the replay (View Replay), 1 drive again, 2 the main menu.

## The buttons' rectangles (word_3BCEC, word_3BCF6, hiscore_buttons_y1/y2); the fifth is Continue.
const BUTTONS_X1 := [4, 84, 164, 244, 128]
const BUTTONS_X2 := [75, 155, 235, 315, 199]
const BUTTONS_Y1 := [174, 174, 174, 174, 174]
const BUTTONS_Y2 := [197, 197, 197, 197, 197]
## word_3BCDE, word_3BCE4: the pick of a text that would repeat the last one's.
const REPEAT_3 := [2, 0, 1]
const REPEAT_4 := [1, 0, 3, 2]
const BEVEL_DARK := 8  # word_407D2
const FRAME_TICKS := 0x1E

var screen: MenuScreen
var menus: Menus
var _blink_time := 0
var _blink_colour := 0
var _font: GameFont
var _fontn: GameFont
var _misc: ResFile
var _opp_res: ResFile
var _pictures: ResFile
var _sequence := PackedByteArray()
var _frame := 0  # var_8E
var _shown := 0  # var_6C
var _anim_time := FRAME_TICKS  # var_42
var _pic_x := 0  # var_8C
var _pic_y := 0  # var_90
var _hs := HighScores.new()


func _init(owner: Menus) -> void:
	menus = owner
	screen = owner.screen


func run(config: Dictionary) -> int:
	var choice := await _run(config)
	await menus.audio_unload()  # loc_1440C: the song stops as the screen is left
	return choice


func _run(config: Dictionary) -> int:
	var view: TrackView = menus.race_view
	var stats: Dictionary = view.race.state.stats if view != null and view.race != null else {}
	var total := int(stats.get("total_finish", 0))
	var penalty := int(stats.get("penalty", 0))
	var field_144 := int(stats.get("field_144", 0))
	var p_end := int(stats.get("p_end_frame", 0))
	var o_end := int(stats.get("o_end_frame", 0))
	var fps: int = view.race.state.fps if view != null and view.race != null else CarSim.TICKS_PER_SECOND
	var opponent := int(config["opponent"])
	_font = screen.font
	_fontn = GameFont.load_file(screen.data_dir.path_join("FONTN.FNT"))
	_misc = ResFile.load_file(screen.data_dir.path_join("MISC.PRE"))
	if opponent != 0:
		var driver := OpponentData.load_driver(screen.data_dir, opponent)
		_opp_res = driver.res if driver != null else null
	var wnd := Bitmap8.new()
	wnd.clear(0)
	CarMenu.draw_button(wnd, null, "", 0, 0, 0x140, 0x64, CarMenu.LIGHT, CarMenu.DARK, CarMenu.FACE, 0)
	CarMenu.draw_button(wnd, null, "", 0, 0x65, 0x140, 0x63, CarMenu.LIGHT, CarMenu.DARK, CarMenu.FACE, 0)
	# the statistics; a second player's race (CarSim.human, not in the original): the player's in the
	# upper panel, the second player's in the lower, under "Player 1" / "Player 2" (" wins!" the winner)
	var two := view != null and view.race != null and view.race.opponent != null and view.race.opponent.human
	var outcome := 2  # var_18: 0 the player won, 1 the opponent, 2 neither
	if two:
		if field_144 == 0:
			if total != 0:
				outcome = 0
		elif total == 0 or field_144 < total:
			outcome = 1
		else:
			outcome = 0
		_player_stats(wnd, 0x0C, 1, outcome == 0, total, penalty, p_end, stats, "", fps)
		_player_stats(wnd, 0x69, 2, outcome == 1, field_144, int(stats.get("o_penalty", 0)), o_end, stats, "o_", fps)
	else:
		var y := 0x6B
		var text := _t("elt")
		if total != 0:
			text += GameFont.format_time(total - penalty, fps, true)
			y = _line(wnd, text, y)
			if penalty != 0:
				y = _line(wnd, _t("ppt") + GameFont.format_time(penalty, fps, true), y)
		else:
			y = _line(wnd, text + _t("dnf"), y)
		if opponent != 0:
			if field_144 == 0:
				text = _t("olt") + _t("dnf")
				if total != 0:
					outcome = 0
			elif total == 0 or field_144 < total:
				text = _t("owt") + GameFont.format_time(field_144, fps, true)
				outcome = 1
			else:
				text = _t("olt") + GameFont.format_time(field_144, fps, true)
				outcome = 0
			y = _line(wnd, text, y)
		var average := 0
		if p_end != 0:
			average = ((int(stats.get("trav_dist", 0)) / p_end) >> 8) & 0xFFFF
		y = _line(wnd, _t("avs") + GameFont.pad_int(average, 3, false) + _t("mph"), y)
		var impact := int(stats.get("impact_speed", 0))
		if impact != 0:
			y = _line(wnd, _t("imp") + GameFont.pad_int(impact >> 8, 3, false) + _t("mph"), y)
		y = _line(wnd, _t("top") + GameFont.pad_int(int(stats.get("top_speed", 0)) >> 8, 3, false) + _t("mph"), y)
		var jumps := int(stats.get("jump_count", 0))
		if jumps != 0:
			_line(wnd, _t("jum") + GameFont.pad_int(jumps, 3, false), y)
	if outcome == 0:
		menus.file_load_audiores("skidvict", "skidms", "VICT")
	else:
		menus.file_load_audiores("skidover", "skidms", "OVER")
	var with_opponent := opponent  # var_16
	if outcome == 2 and p_end != o_end:
		with_opponent = 0
	if two:
		with_opponent = 0  # not the stand-in driver's animation and words
	var letter := "d"
	if with_opponent != 0:
		_pick_texts(outcome, total)
		if outcome == 1:
			_pictures = ResFile.load_file(screen.data_dir.path_join("OPP%dWIN.PVS" % opponent))
			_sequence = _chunk(_opp_res, "winn")
			menus.eval_picks[1] = (randi() + int(stats.get("frame", 0))) & 1
			if total != 0:
				menus.eval_picks[1] += 2
			letter = "v"
		else:
			_pictures = ResFile.load_file(screen.data_dir.path_join("OPP%dLOSE.PVS" % opponent))
			_sequence = _chunk(_opp_res, "lose")
			menus.eval_picks[1] = (randi() + int(stats.get("frame", 0))) & 3
		if _pictures == null or _sequence.is_empty() or _sequence[0] == 0:
			with_opponent = 0
	# the high score table: only for the track on disk as it was raced
	var table := 0  # var_6E: 0 the table, 1 a new entry, 2 the table asked for, 0xFF unavailable
	var trk := FileSelect.file_path(screen.data_dir, str(config["track_dir"]), str(config["track"]), ".trk")
	var on_disk := FileAccess.get_file_as_bytes(trk) if trk != "" else PackedByteArray()
	if on_disk.is_empty():
		var again := await Dialog.show(screen, 1, true, Menus.text(menus.main_res, "ihd"), -1, -1, Dialog.BORDER_COLOUR)
		if again != 0 and trk != "":
			on_disk = FileAccess.get_file_as_bytes(trk)
	if on_disk.size() < 0x385 or view == null or not _same_track(on_disk, view.track):
		table = 0xFF
	# a race with a sim plugin on (or a replay's of one, which needs it on) never enters a .HIG table
	if menus.game != null and menus.game.plugins != null and menus.game.plugins.any_sim_plugin_on():
		table = 0xFF
	if view != null and view.race != null and view.race.plugins != null and view.race.plugins.registry.changes_race():
		table = 0xFF  # a registration no plugin owns (owner "") still changed this race
	if view != null and view.piece_map != null:
		table = 0xFF  # a track with plugin pieces (TrackRegistry)
	if table != 0xFF:
		var hig := HighScores.file_for(screen.data_dir, str(config["track_dir"]), str(config["track"]))
		if not _hs.load(hig) and not _hs.write_empty(hig):
			table = 0xFF
	var new_time := 0  # var_88
	if table == 0 and total != 0:
		new_time = total
		if _hs.time_of(6) > total:
			table = 1
	_frame = 0
	_anim_time = FRAME_TICKS
	var showing_table := true  # var_14
	var first_blit := 0xFF  # var_52
	var freed := false
	while true:
		# loc_13A1D: the upper panel
		var selected := 1
		if with_opponent != 0 and table == 2:
			table = 0
			_hs.draw_table(wnd, _font, _fontn, menus.main_res, str(config["track"]))
			showing_table = true
		elif with_opponent != 0:
			_draw_opponent(wnd, outcome, letter)
			showing_table = false
			if table > 0 and table != 0xFF:
				table = 0
				showing_table = true
				CarMenu.draw_button(wnd, _font, _t("bct"), 0x81, 0xAF, 0x46, 0x15, CarMenu.LIGHT, CarMenu.DARK, CarMenu.FACE, 0)
				await screen.blit_to_video(wnd, first_blit)
				first_blit = -2
				if not freed:
					menus.game.cover_race()
					freed = true
				_blink_time = 0
				_blink_colour = 0
				menus.idle_counter = 0
				await screen.check_input()
				var waiting := true
				screen.timer_get_delta()
				while waiting:
					var delta := _blink_frame(4, BUTTONS_X1, BUTTONS_X2)
					_animate(delta)
					await screen.frame()
					# input_checking gets di, the number of texts, as its ticks (the original's)
					var key := screen.input_checking(1 if outcome == 2 else 3)
					if key == MenuScreen.KEY_ENTER_CODE or key == MenuScreen.KEY_SPACE_CODE or key == MenuScreen.KEY_ESC_CODE:
						waiting = false
				CarMenu.draw_button(wnd, null, "", 0, 0, 0x140, 0x64, CarMenu.LIGHT, CarMenu.DARK, CarMenu.FACE, 0)
				wnd.set_clip(8, 0x138, BUTTONS_Y1[0], BUTTONS_Y2[0] + 1)
				wnd.clear(CarMenu.FACE)
				wnd.reset_clip()
				await _enter_hiscore(wnd, config, new_time, outcome)
		else:
			if table > 0 and table != 0xFF:
				await screen.check_input()
				if not freed:
					menus.game.cover_race()
					freed = true
				await _enter_hiscore(wnd, config, new_time, 0)
				table = 0
				first_blit = -2
			elif table == 0xFF and not two:
				var na := _t("hna")
				Menus.draw_outlined(wnd, _font, na, Dialog._trunc_half(320 - _font.text_width(na)), 0x32, Dialog.DIALOG_FNT_COLOUR, 0)
			elif not two:
				_hs.draw_table(wnd, _font, _fontn, menus.main_res, str(config["track"]))
		# loc_13FDA: the buttons
		var drawn := 1
		_blink_time = 0
		_blink_colour = 0
		menus.idle_counter = 0
		var three := with_opponent == 0 or table == 0xFF
		var shift := -36 if three else 0  # var_9C
		if not three:
			CarMenu.draw_button(wnd, _font, _t("bev" if showing_table else "bhi"), BUTTONS_X1[0] + 1, 0xAF, 0x46, 0x15, CarMenu.LIGHT, CarMenu.DARK, CarMenu.FACE, 0)
		CarMenu.draw_button(wnd, _font, _t("brp"), shift + BUTTONS_X1[1] + 1, 0xAF, 0x46, 0x15, CarMenu.LIGHT, CarMenu.DARK, CarMenu.FACE, 0)
		CarMenu.draw_button(wnd, _font, _t("bra" if with_opponent != 0 else "bdr"), shift + BUTTONS_X1[2] + 1, 0xAF, 0x46, 0x15, CarMenu.LIGHT, CarMenu.DARK, CarMenu.FACE, 0)
		CarMenu.draw_button(wnd, _font, _t("bmm"), shift + BUTTONS_X1[3] + 1, 0xAF, 0x46, 0x15, CarMenu.LIGHT, CarMenu.DARK, CarMenu.FACE, 0)
		var x1: Array[int] = []
		var x2: Array[int] = []
		for i in 4:
			x1.append(BUTTONS_X1[i] + shift)
			x2.append(BUTTONS_X2[i] + shift)
		await screen.check_input()
		await screen.blit_to_video(wnd, first_blit)
		first_blit = -2
		if not freed:
			menus.game.cover_race()
			freed = true
		var toggled := false
		while not toggled:
			if selected != drawn:
				drawn = selected
				CarMenu._copy_rect(wnd, screen.video, 0, 320, BUTTONS_Y1[0], BUTTONS_Y2[0] + 1)
				screen.timer_get_delta()
				_blink_time = 0
				_blink_colour = 0
				menus.idle_counter = 0
			var delta := _blink_frame(selected, x1, x2)
			if not showing_table and outcome != 2:
				_animate(delta)
			await screen.frame()
			var hit := -1
			if three:
				hit = screen.hit_test(3, x1.slice(1), x2.slice(1), BUTTONS_Y1.slice(1), BUTTONS_Y2.slice(1))
				if hit != -1:
					hit += 1
			else:
				hit = screen.hit_test(4, x1, x2, BUTTONS_Y1, BUTTONS_Y2)
			if hit != -1:
				selected = hit
			var key := screen.input_checking(delta)
			match key:
				MenuScreen.KEY_ENTER_CODE, MenuScreen.KEY_SPACE_CODE:
					if selected == 0:
						CarMenu.draw_button(wnd, null, "", 0, 0, 0x140, 0x64, CarMenu.LIGHT, CarMenu.DARK, CarMenu.FACE, 0)
						table = 0 if showing_table else 2
						toggled = true
					else:
						return selected - 1  # 0 View Replay, 1 Drive, 2 Main Menu
				MenuScreen.KEY_LEFT_CODE:
					if three:
						selected = 3 if selected <= 1 else selected - 1
					else:
						selected = 3 if selected == 0 else selected - 1
				MenuScreen.KEY_RIGHT_CODE:
					if selected < 3:
						selected += 1
					else:
						selected = 1 if three else 0
	return 2


## A line of the statistics: outlined, centred, 10 rows down for the next.
func _line(wnd: Bitmap8, text: String, y: int) -> int:
	Menus.draw_outlined(wnd, _font, text, Dialog._trunc_half(320 - _font.text_width(text)), y, Dialog.DIALOG_FNT_COLOUR, 0)
	return y + 10


## A second player's race: one player's statistics from row `y` (prefix "o_" the second player's
## counts), as the lower panel's lines, under the player's name.
func _player_stats(wnd: Bitmap8, y: int, seat: int, won: bool, finish: int, pen: int, end_frame: int, stats: Dictionary, prefix: String, fps: int) -> void:
	y = _line(wnd, ("Player %d wins!" if won else "Player %d") % seat, y)
	if finish != 0:
		y = _line(wnd, _t("elt") + GameFont.format_time(finish - pen, fps, true), y)
		if pen != 0:
			y = _line(wnd, _t("ppt") + GameFont.format_time(pen, fps, true), y)
	else:
		y = _line(wnd, _t("elt") + _t("dnf"), y)
	var average := 0
	if end_frame != 0:
		average = ((int(stats.get(prefix + "trav_dist", 0)) / end_frame) >> 8) & 0xFFFF
	y = _line(wnd, _t("avs") + GameFont.pad_int(average, 3, false) + _t("mph"), y)
	var impact := int(stats.get(prefix + "impact_speed", 0))
	if impact != 0:
		y = _line(wnd, _t("imp") + GameFont.pad_int(impact >> 8, 3, false) + _t("mph"), y)
	y = _line(wnd, _t("top") + GameFont.pad_int(int(stats.get(prefix + "top_speed", 0)) >> 8, 3, false) + _t("mph"), y)
	var jumps := int(stats.get(prefix + "jump_count", 0))
	if jumps != 0:
		_line(wnd, _t("jum") + GameFont.pad_int(jumps, 3, false), y)


func _t(id: String) -> String:
	return Menus.text(_misc, id) if _misc != null else ""


## The texts' letters: a or b or c for the first and third (not the last one's again), and the second.
func _pick_texts(outcome: int, total: int) -> void:
	var last: Array = menus.eval_picks.duplicate()
	var first := randi() % 3
	if first == last[0]:
		first = REPEAT_3[first]
	var third := randi() % 3
	if third == last[2]:
		third = REPEAT_3[third]
	var second := 0
	if outcome == 1:
		second = randi() % 2 + (2 if total != 0 else 0)
	else:
		second = randi() % 4
	if second == last[1]:
		second = REPEAT_4[second]
	menus.eval_picks = [first, second, third]


## The opponent in its frame at the right of the upper panel, and its words at the left.
func _draw_opponent(wnd: Bitmap8, outcome: int, letter: String) -> void:
	var first := StuntsSprite.parse(_pictures.chunks["op01"])
	_pic_x = 0x138 - first.width
	_pic_y = (0x63 - first.height) >> 1
	draw_bevel(wnd, _pic_x - 3, _pic_y - 3, first.width + 5, first.height + 5, Dialog.DIALOG_FNT_COLOUR, 0, BEVEL_DARK)
	wnd.put_at(_picture(_frame), _pic_x, _pic_y)
	_shown = _frame
	var ids: Array[String] = []
	if outcome == 2:
		ids.append("d4a")
	else:
		var picks: Array = menus.eval_picks
		for i in 3:
			ids.append(letter + str(i + 1) + char(0x61 + int(picks[i])))
	# word-wrapped from (8, 8), 8 rows a line, short of the picture by 16 columns and 80 characters
	var line_y := 8
	var line := ""
	var line_w := 0
	var word := ""
	for id in ids:
		var said := Menus.text(_opp_res, id) if _opp_res != null else ""
		# each character, then the text's terminating 0 (an empty string here)
		for k in said.length() + 1:
			var c := said[k] if k < said.length() else ""
			if c != " " and c != "":
				word += c
				continue
			var w := _fontn.text_width(word)
			if w + line_w < _pic_x - 0x10 and line.length() + word.length() < 0x50:
				line += word
				line_w += w
			else:
				wnd.text(_fontn, line, 8, line_y, 0)
				line_y += 8
				line = word.substr(1) if word.begins_with(" ") else word
				line_w = _fontn.text_width(line)
			word = " "
	if line.length() != 0:
		wnd.text(_fontn, line, 8, line_y, 0)


func _picture(index: int) -> StuntsSprite:
	return StuntsSprite.parse(_pictures.chunks["op0" + char(0x30 + _sequence[index])])


## The next frame every 30 ticks, drawn on the screen when it changes.
func _animate(delta: int) -> void:
	_anim_time += delta
	if _anim_time >= FRAME_TICKS:
		_anim_time -= FRAME_TICKS
		_frame += 1
		if _frame >= _sequence.size() or _sequence[_frame] == 0:
			_frame = 0
	if _frame != _shown:
		_shown = _frame
		screen.video.put_at(_picture(_frame), _pic_x, _pic_y)


## enter_hiscore: when `time` beats the table's last, the new entry (no name yet; the car's name,
## the outcome, the driver and the opponent's car) at its place in the table, which dissolves in;
## "inh" asks for the name (read_line, 16 characters, the last name given to start with), the table
## dissolves in again with it and is written to the .HIG file.
func _enter_hiscore(wnd: Bitmap8, config: Dictionary, time: int, outcome: int) -> void:
	var view: TrackView = menus.race_view
	if view != null and view.race != null and view.race.state.fps == 10:
		time <<= 1  # the table keeps 20ths of a second
	if _hs.time_of(6) > time:
		var e := PackedByteArray()
		e.resize(HighScores.ENTRY_SIZE)
		_put(e, 0x11, _car_name(str(config["car"]), "gnam"))
		e[0x29] = outcome
		var opponent := int(config["opponent"])
		if opponent != 0:
			var opp_car := str(config["opp_car"]) if str(config["opp_car"]) != "" else str(config["car"])
			_put(e, 0x2A, Menus.text(_opp_res, "nam") if _opp_res != null else "")
			e[0x2C] = 0x2F
			_put(e, 0x2D, _car_name(opp_car, "gsna"))
		else:
			_put(e, 0x2A, " ")
		e.encode_u16(HighScores.TIME, time)
		_hs.insert(time, e)
		_hs.draw_table(wnd, _font, _fontn, menus.main_res, str(config["track"]))
		await screen.blit_to_video(wnd, -1)
		var fields := [0, 0]
		await Dialog.show(screen, 3, false, _t("inh"), -1, -1, Dialog.BORDER_COLOUR, fields)
		await screen.check_input()
		var typed := await ReadLine.run(screen, menus.last_name, 0x10, fields[0], fields[1], Dialog.DIALOG_FNT_COLOUR, Dialog.BACK_COLOUR)
		menus.last_name = typed[1]
		_put(e, 0, menus.last_name)
		_hs.entries[6] = e
		_hs.draw_table(wnd, _font, _fontn, menus.main_res, str(config["track"]))
		await screen.blit_to_video(wnd, -1)
		_hs.write()
	_hs.draw_table(wnd, _font, _fontn, menus.main_res, str(config["track"]))


## A car's resource text (gnam: its full name, gsna: its short one).
func _car_name(id: String, chunk: String) -> String:
	var res := ResFile.load_file(StuntsData.car_dir(screen.data_dir, id).path_join("CAR%s.RES" % id))
	return _chunk(res, chunk).get_string_from_ascii()


static func _chunk(res: ResFile, id: String) -> PackedByteArray:
	if res == null:
		return PackedByteArray()
	return res.chunks.get(id, PackedByteArray())


## strcpy into the entry at `offset` (with its 0).
static func _put(e: PackedByteArray, offset: int, s: String) -> void:
	var b := s.to_ascii_buffer()
	for i in b.size():
		if offset + i < e.size():
			e[offset + i] = b[i]
	if offset + b.size() < e.size():
		e[offset + b.size()] = 0


## td14_elem_map_main against the file: the 900 element bytes and the skybox.
static func _same_track(bytes: PackedByteArray, track: Track) -> bool:
	if track == null:
		return false
	for i in Track.SIZE * Track.SIZE:
		if bytes[i] != track.items[i]:
			return false
	return bytes[Track.SIZE * Track.SIZE] == track.skybox


## draw_lines_unk(x, y, w, h, light, inner, dark): three lines each side, the outer two light on
## the top and left and dark on the bottom and right, the inner one `inner` all round.
static func draw_bevel(b: Bitmap8, x: int, y: int, w: int, h: int, light: int, inner: int, dark: int) -> void:
	var r := x + w
	var bottom := y + h
	CarMenu._line(b, x, y, r, y, light)
	CarMenu._line(b, x + 1, y + 1, r - 1, y + 1, light)
	CarMenu._line(b, x + 2, y + 2, r - 2, y + 2, inner)
	CarMenu._line(b, x, y, x, bottom, light)
	CarMenu._line(b, x + 1, y + 1, x + 1, bottom - 1, light)
	CarMenu._line(b, x + 2, y + 2, x + 2, bottom - 2, inner)
	CarMenu._line(b, x, bottom, r, bottom, dark)
	CarMenu._line(b, x + 1, bottom - 1, r - 1, bottom - 1, dark)
	CarMenu._line(b, x + 2, bottom - 2, r - 2, bottom - 2, inner)
	CarMenu._line(b, r, y, r, bottom, dark)
	CarMenu._line(b, r - 1, y + 1, r - 1, bottom - 1, dark)
	CarMenu._line(b, r - 2, y + 2, r - 2, bottom - 2, inner)


## mouse_timer_sprite_unk on button `i` of the rectangles.
func _blink_frame(i: int, x1: Array, x2: Array) -> int:
	var delta := screen.timer_get_delta()
	_blink_time += delta
	while _blink_time > 60:
		_blink_time -= 60
	var colour := Menus.FRAME_COLOUR_A if _blink_time > 30 else Menus.FRAME_COLOUR_B
	if _blink_colour != colour:
		_blink_colour = colour
		screen.video.frame(x1[i], BUTTONS_Y1[i], x2[i], BUTTONS_Y2[i], colour)
	return delta
