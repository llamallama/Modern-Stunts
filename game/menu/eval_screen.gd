class_name EvalScreen
extends RefCounted
## end_hiscore (seg000.asm): the race's statistics, the opponent's animation or
## the high score table; returns 0 View Replay, 1 Drive again, 2 Main Menu.

## The most characters of one opponent text that are wrapped.
const MAX_SAID := 2048
## Button rects (word_3BCEC, word_3BCF6, hiscore_buttons_y1/y2); 5th: Continue.
const BUTTONS_X1 := [4, 84, 164, 244, 128]
const BUTTONS_X2 := [75, 155, 235, 315, 199]
const BUTTONS_Y1 := [174, 174, 174, 174, 174]
const BUTTONS_Y2 := [197, 197, 197, 197, 197]
## word_3BCDE, word_3BCE4: the pick of a text that would repeat the last one's.
const REPEAT_3 := [2, 0, 1]
const REPEAT_4 := [1, 0, 3, 2]
const BEVEL_DARK := 8  # word_407D2
const FRAME_TICKS := 0x1E
## The statistics' first row, and the rows between lines.
const STATS_Y := 0x6B
const LINE_STEP := 10
## The x span sprite_set_1_size clears under the buttons; the legend's row
## clear uses it too.
const PANEL_LEFT := 8
const PANEL_RIGHT := 0x138
## Not in the original: the plugin times legend, on the statistics' sixth
## row; a design choice.
const LEGEND_Y := STATS_Y + 5 * LINE_STEP

## Characters scanned and measured by the last wrap_words, which the
## broken-file tests compare.
static var steps := 0

var screen: MenuScreen
var menus: Menus
var _blink := FrameBlinker.new()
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
var _board := ScoreBoard.new()
## The file a new entry goes in: the board's .HIG, or for a plugin race
## its .HIX.
var _own: HighScores
## The row under the statistics; the legend shows when it is at most LEGEND_Y.
var _free_y := 0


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
	# the statistics, or the evaluation filter's lines (not in the original)
	var shown := _evaluation(view, stats, fps, opponent)
	var outcome := 2  # var_18: 0 the player won, 1 the opponent, 2 neither
	_free_y = STATS_Y
	if not (shown["lines"] as Array).is_empty():
		outcome = clampi(int(shown["outcome"]), 0, 2)
		for line: Variant in shown["lines"]:
			_free_y = maxi(_free_y, _line(wnd, str(line[1]), int(line[0])))
	else:
		var y := STATS_Y
		# loc_13281: a continued race says so
		var continued: bool = total != 0 and view.race.state.continued
		for row in time_texts(_t, fps, total, penalty, _t("con") if continued else ""):
			y = _line(wnd, row, y)
		if opponent != 0:
			outcome = outcome_of(total, field_144)
			var text := _t("olt") + _t("dnf")
			if field_144 != 0:
				text = _t("owt" if outcome == 1 else "olt") + GameFont.format_time(field_144, fps, true)
			y = _line(wnd, text, y)
		for row in stat_texts(_t, p_end, stats):
			y = _line(wnd, row, y)
		_free_y = y
	if outcome == 0:
		menus.file_load_audiores("skidvict", "skidms", "VICT")
	else:
		menus.file_load_audiores("skidover", "skidms", "OVER")
	var with_opponent := opponent  # var_16
	if outcome == 2 and p_end != o_end:
		with_opponent = 0
	if not bool(shown["driver"]):
		with_opponent = 0  # not the driver's animation and words (the evaluation filter's)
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
		elif not _pictures.chunks.has("op01") or not _frames_exist():
			push_warning("An opponent picture file lacks a frame its sequence uses.")
			with_opponent = 0
	# the high score table: only for the track on disk as it was raced
	var table := 0  # var_6E: 0 the table, 1 a new entry, 2 the table asked for, 0xFF unavailable
	var trk := FileSelect.file_path(screen.data_dir, str(config["track_dir"]), str(config["track"]), ".trk")
	var on_disk := on_disk_track(trk)
	if on_disk.is_empty():
		var again := await Dialog.show(screen, 1, true, Menus.text(menus.main_res, "ihd"), -1, -1, Dialog.BORDER_COLOUR)
		if again != 0 and trk != "":
			on_disk = on_disk_track(trk)
	if on_disk.size() < 0x385 or view == null or not _same_track(on_disk, view.track):
		table = 0xFF
	if not bool(shown["table"]):
		table = 0xFF  # not in the original: a hidden table takes no new time
	var with_plugins := _plugin_race(view)
	if table != 0xFF:
		_board.load(screen.data_dir, str(config["track_dir"]), str(config["track"]))
		if not with_plugins and not _board.ensure_plain_file():
			table = 0xFF
	if table != 0xFF and bool(shown["table"]):
		_draw_legend(wnd)
	_own = _board.plugin if with_plugins else _board.plain
	var new_time := 0  # var_88
	# loc_139E1's test byte_43966, 6: no entry after a replay from here or a
	# continued race
	var replayed: bool = view != null and view.race != null and (view.race.state.eval_replay or view.race.state.continued)
	if table == 0 and total != 0 and not replayed:
		new_time = total
		if _board.last_time() > total:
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
			_board.draw(wnd, _font, _fontn, menus.main_res, str(config["track"]))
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
				_blink.reset()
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
				wnd.set_clip(PANEL_LEFT, PANEL_RIGHT, BUTTONS_Y1[0], BUTTONS_Y2[0] + 1)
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
			elif table == 0xFF and bool(shown["table"]):
				var na := _t("hna")
				Menus.draw_outlined(wnd, _font, na, Dialog.centre_x(_font, na), 0x32, Dialog.DIALOG_FNT_COLOUR, 0)
			elif bool(shown["table"]):
				_board.draw(wnd, _font, _fontn, menus.main_res, str(config["track"]))
		# loc_13FDA: the buttons
		var drawn := 1
		_blink.reset()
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
				CarMenu.copy_rect(wnd, screen.video, 0, 320, BUTTONS_Y1[0], BUTTONS_Y2[0] + 1)
				screen.timer_get_delta()
				_blink.reset()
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


## The legend's row under the statistics, when free: cleared, then the
## legend drawn if a pink row is shown.
func _draw_legend(wnd: Bitmap8) -> void:
	if _free_y > LEGEND_Y:
		return
	wnd.fill(PANEL_LEFT, LEGEND_Y, PANEL_RIGHT - PANEL_LEFT, _fontn.height(), CarMenu.FACE)
	if _board.shows_plugin_rows():
		_board.draw_legend(wnd, _fontn, LEGEND_Y)


## A line of the statistics: outlined, centred, LINE_STEP down for the next.
func _line(wnd: Bitmap8, text: String, y: int) -> int:
	Menus.draw_outlined(wnd, _font, text, Dialog.centre_x(_font, text), y, Dialog.DIALOG_FNT_COLOUR, 0)
	return y + LINE_STEP


## Not in the original: whether a plugin changed the race, so that its time
## goes in the .HIX.
func _plugin_race(view: TrackView) -> bool:
	if menus.game != null and menus.game.plugins != null and menus.game.plugins.any_sim_plugin_on():
		return true
	if view != null and view.race != null and view.race.plugins != null and view.race.plugins.registry.changes_race():
		return true  # a registration no plugin owns (owner "") still changed this race
	return view != null and view.piece_map != null  # plugin pieces (TrackRegistry)


## The plugins' evaluation filter's `shown` (docs/plugins/menus.md); without
## plugins, the original's.
func _evaluation(view: TrackView, stats: Dictionary, fps: int, opponent: int) -> Dictionary:
	var shown := {"lines": [], "outcome": 2, "driver": true, "table": true}
	var host: PluginHost = menus.game.plugins if menus.game != null else null
	if host == null or not host.joined("evaluation"):
		return shown
	var human := view != null and view.race != null and view.race.human_opponent
	var about := {"stats": stats.duplicate(), "fps": fps, "opponent": opponent, "human_opponent": human, "text": _t}
	about.make_read_only()
	var out: Variant = host.filter_hook("evaluation", shown.duplicate(true), [about])
	if out is Dictionary:
		for key: String in shown:
			if (out as Dictionary).has(key):
				shown[key] = out[key]
	if not shown["lines"] is Array:
		shown["lines"] = []
	return shown


## var_18 for the opponent's finish `field_144` against the player's `total`
## (0 means no finish): 0 the player won, 1 the opponent, 2 neither.
static func outcome_of(total: int, field_144: int) -> int:
	if field_144 == 0:
		return 0 if total != 0 else 2
	return 1 if total == 0 or field_144 < total else 0


## The time lines: the elapsed time (then `suffix`), or its dnf, and the
## penalty. `t` maps a text id to the game's text.
static func time_texts(t: Callable, fps: int, finish: int, penalty: int, suffix := "") -> Array[String]:
	var texts: Array[String] = []
	if finish == 0:
		texts.append(t.call("elt") + t.call("dnf"))
		return texts
	texts.append(t.call("elt") + GameFont.format_time(finish - penalty, fps, true) + suffix)
	if penalty != 0:
		texts.append(t.call("ppt") + GameFont.format_time(penalty, fps, true))
	return texts


## The lines of average and top speed, impact and jumps, from the race's
## `stats` and the frame `end_frame` at which the car finished.
static func stat_texts(t: Callable, end_frame: int, stats: Dictionary) -> Array[String]:
	var average := 0
	if end_frame != 0:
		average = ((int(stats.get("trav_dist", 0)) / end_frame) >> 8) & 0xFFFF
	var texts: Array[String] = [t.call("avs") + GameFont.pad_int(average, 3, false) + t.call("mph")]
	var impact := int(stats.get("impact_speed", 0))
	if impact != 0:
		texts.append(t.call("imp") + GameFont.pad_int(impact >> 8, 3, false) + t.call("mph"))
	texts.append(t.call("top") + GameFont.pad_int(int(stats.get("top_speed", 0)) >> 8, 3, false) + t.call("mph"))
	var jumps := int(stats.get("jump_count", 0))
	if jumps != 0:
		texts.append(t.call("jum") + GameFont.pad_int(jumps, 3, false))
	return texts


func _t(id: String) -> String:
	return Menus.text(_misc, id) if _misc != null else ""


## The three texts' letters (a, b, c...), none repeating the last race's pick.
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


## The opponent framed at the right of the upper panel, its words at the left.
func _draw_opponent(wnd: Bitmap8, outcome: int, letter: String) -> void:
	var first := StuntsSprite.parse(_pictures.chunks["op01"])
	_pic_x = 0x138 - first.width
	_pic_y = (0x63 - first.height) >> 1
	CarMenu.draw_bevel(wnd, _pic_x - 3, _pic_y - 3, first.width + 5, first.height + 5, Dialog.DIALOG_FNT_COLOUR, 0, BEVEL_DARK)
	wnd.put_at(_picture(_frame), _pic_x, _pic_y)
	_shown = _frame
	var ids: Array[String] = []
	if outcome == 2:
		ids.append("d4a")
	else:
		var picks: Array = menus.eval_picks
		for i in 3:
			ids.append(letter + str(i + 1) + char(0x61 + int(picks[i])))
	var texts: Array[String] = []
	for id in ids:
		texts.append(Menus.text(_opp_res, id) if _opp_res != null else "")
	# wrapped at (8, 8), 8 rows a line, 16 columns before the picture, < 80 chars
	var line_y := 8
	for line in wrap_words(texts, _fontn, _pic_x - 0x10):
		wnd.text(_fontn, line, 8, line_y, 0)
		line_y += 8


## The opponent's texts split at spaces and packed into lines narrower than
## `width`, under 80 characters. Each text is cut to MAX_SAID characters first.
static func wrap_words(texts: Array[String], font: GameFont, width: int) -> PackedStringArray:
	steps = 0
	var out := PackedStringArray()
	var line := ""
	var line_w := 0
	var lead := ""  # the space that starts every word but the first
	for full in texts:
		var said := full.left(MAX_SAID)
		var start := 0
		# each word to its space, then the text's end (the terminating 0)
		for k in said.length() + 1:
			steps += 1
			if k < said.length() and said[k] != " ":
				continue
			var word := lead + said.substr(start, k - start)
			start = k + 1
			steps += word.length()
			var w := font.text_width(word)
			if w + line_w < width and line.length() + word.length() < 0x50:
				line += word
				line_w += w
			else:
				out.append(line)
				line = word.substr(1) if word.begins_with(" ") else word
				steps += line.length()
				line_w = font.text_width(line)
			lead = " "
	if line.length() != 0:
		out.append(line)
	return out


## Every frame the sequence names, up to its 0, is a chunk of the pictures.
func _frames_exist() -> bool:
	for id in _sequence:
		if id == 0:
			break
		if not _pictures.chunks.has("op0" + char(0x30 + id)):
			return false
	return true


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


## enter_hiscore: when `time` beats the table's last, the new entry shown in
## place, "inh" asks for the name (read_line, 16 characters), its file written.
func _enter_hiscore(wnd: Bitmap8, config: Dictionary, time: int, outcome: int) -> void:
	var view: TrackView = menus.race_view
	if view != null and view.race != null and view.race.state.fps == 10:
		time <<= 1  # the table keeps 20ths of a second
	if _board.last_time() > time:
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
		_own.insert(time, e)
		_board.draw(wnd, _font, _fontn, menus.main_res, str(config["track"]))
		_draw_legend(wnd)
		await screen.blit_to_video(wnd, -1)
		var fields := [0, 0]
		await Dialog.show(screen, 3, false, _t("inh"), -1, -1, Dialog.BORDER_COLOUR, fields)
		await screen.check_input()
		var typed := await ReadLine.run(screen, menus.last_name, 0x10, fields[0], fields[1], Dialog.DIALOG_FNT_COLOUR, Dialog.BACK_COLOUR, false)
		menus.last_name = typed[1]
		_put(e, 0, menus.last_name)
		_own.entries[6] = e
		_board.draw(wnd, _font, _fontn, menus.main_res, str(config["track"]))
		_draw_legend(wnd)
		await screen.blit_to_video(wnd, -1)
		if not _own.write():
			push_warning("The high scores file could not be written")
	_board.draw(wnd, _font, _fontn, menus.main_res, str(config["track"]))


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


## The track file's bytes; empty when missing or longer than a track.
static func on_disk_track(path: String) -> PackedByteArray:
	return ResFile.read_capped(path, Track.FILE_SIZE) if path != "" else PackedByteArray()


## td14_elem_map_main against the file: the 900 element bytes and the skybox.
static func _same_track(bytes: PackedByteArray, track: Track) -> bool:
	if track == null:
		return false
	for i in Track.SIZE * Track.SIZE:
		if bytes[i] != track.items[i]:
			return false
	return bytes[Track.SIZE * Track.SIZE] == track.skybox


## mouse_timer_sprite_unk on button `i` of the rectangles.
func _blink_frame(i: int, x1: Array, x2: Array) -> int:
	return _blink.frame(screen, x1[i], BUTTONS_Y1[i], x2[i], BUTTONS_Y2[i])
