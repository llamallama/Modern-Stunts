class_name ReplayPanel
extends RefCounted
## run_game's replay mode (seg005.asm): the replay panel over the race, its
## buttons (loc_24D20) and the Replay Menu; run returns the action picked.

## Menu first: Circle backs out here, though it is Next camera in a race.
const GROUPS := ["menu", "camera", "replay"]

## game_camera_buttons_*: >>, <<, fast play, play, stop, back to start, menu;
## zoom and pan (camera modes 2 and 3) over the camera picture.
const BUTTONS_X1 := [272, 109, 274, 232, 190, 151, 108, 66, 10]
const BUTTONS_X2 := [314, 151, 314, 274, 232, 190, 151, 91, 47]
const BUTTONS_Y1 := [176, 176, 156, 156, 156, 156, 156, 156, 156]
const BUTTONS_Y2 := [193, 193, 173, 173, 173, 173, 173, 193, 193]
## game_camera_buttons_count: the last button index per camera mode.
const BUTTON_COUNT := [6, 6, 8, 7]
## The focus by Left, Right, Up, Down (byte_3E9DC, _3E9E6, _3E9F0, _3E9FA).
const LEFT := [1, 7, 3, 4, 5, 6, 7, 8, 8]
const RIGHT := [0, 0, 2, 2, 3, 4, 5, 1, 7]
const UP := [2, 6, 2, 3, 4, 5, 6, 7, 8]
const DOWN := [0, 1, 0, 0, 1, 1, 1, 7, 8]
## gameunk_button: the camera picture (Enter there changes the camera).
const PICTURE := Rect2i(0, 151, 104, 49)
const FORWARD_BUTTON := 0
const BACK_BUTTON := 1
const FAST_BUTTON := 2
const PLAY_BUTTON := 3
const STOP_BUTTON := 4
const START_BUTTON := 5
const MENU_BUTTON := 6
const ZOOM_BUTTON := 7
const PAN_BUTTON := 8
const BAR_COLOUR := 1  # word_407FC
const MARK_COLOUR := 4  # word_407FE
## The panel's top row (height_above_replaybar).
const PANEL_TOP := 151
## The replay menu's items as show_dialog numbers them.
const RETURN_TO_REPLAY := 0
const RETURN_TO_EVALUATION := 1
const RESTART := 2
const CONTINUE := 3
const LOAD := 4
const SAVE := 5
const DISPLAY_OPTIONS := 6
const MAIN_MENU := 7
## Display Options' items (GAME.PRE "mdo"; loc_247E8 ...): dashboard, replay
## bar, camera, graphic levels (greyed: a deviation), follow opponent.
const DISPLAY_KEYS := ["d", "r", "c", "", "t"]
const FOLLOW_ITEM := 4
const GRAPHICS_ITEM := 3
## Keys of handle_ingame_kb_shortcuts as the race takes them.
const SHORTCUTS := {0x64: "d", 0x44: "d", 0x63: "c", 0x43: "c", 0x74: "t", 0x72: "r", 0x52: "r",
	0x3B00: "1", 0x3C00: "2", 0x3D00: "3", 0x3E00: "4"}
## The seven buttons' pictures, not lit and lit (the last has no lit one).
const BUTTONS_OFF := ["bof6", "bof5", "bof4", "bof3", "bof2", "bof1", "bof0"]
const BUTTONS_ON := ["bon6", "bon5", "bon4", "bon3", "bon2", "bon1", "bof0"]
## Ticks per frame while the race catches up after a jump (the original runs
## them as fast as it can).
const CATCH_UP_PER_FRAME := 200

var screen: MenuScreen
var menus: Menus
var _view: TrackView
var _shapes := {}
var _fontled: GameFont
var _game_res: ResFile
var _lit := STOP_BUTTON  # byte_40E6A: loop_game(2, 4) on entering the replay
var _bar_shown := false
## What the panel last drew (_draw); [] when something drew over it since.
var _drawn := []
var _config: Dictionary


func _init(owner: Menus) -> void:
	menus = owner
	screen = owner.screen


func run(config: Dictionary) -> String:
	return await MenuScreen.with_groups(screen, PackedStringArray(GROUPS), _run.bind(config))


func _run(config: Dictionary) -> String:
	_config = config
	_view = menus.race_view
	var sdgame := screen.load_pvs("sdgame")
	for id in ["rply", "rpic", "rpac", "rpmc", "rptc"] + BUTTONS_OFF + ["zoom", "pann"] + BUTTONS_ON.slice(0, 6):
		if sdgame != null and sdgame.chunks.has(id):
			_shapes[id] = StuntsSprite.parse(sdgame.chunks[id])
	_fontled = GameFont.load_file(screen.data_dir.path_join("FONTLED.FNT"))
	_game_res = ResFile.load_file(screen.data_dir.path_join("GAME.PRE"))
	_lit = STOP_BUTTON
	_view.replay_ended = false
	_layout()
	if Debug.ENABLED and menus.replay_play_at_once:
		menus.replay_play_at_once = false
		_view.replay_to_start()
		_lit = PLAY_BUTTON
		_view.replay_play(false)
		_layout()
	screen.timer_get_delta()
	while true:
		await screen.frame()
		var race := _view.race
		var mode := race.camera.mode
		if _view.replay_ended:
			# run_game at byte_449DA: loop_game(0), loop_game(2, 4): stopped at its end
			_view.replay_ended = false
			_lit = STOP_BUTTON
			_layout()
		# loc_23FB8: the focus kept on the mode's buttons (not in mode 2)
		if menus.replay_focus > BUTTON_COUNT[mode] and mode != 2:
			menus.replay_focus = BUTTON_COUNT[mode]
		var key := screen.input_checking(screen.timer_get_delta())
		var hit := screen.hit_test(BUTTON_COUNT[mode] + 1, BUTTONS_X1, BUTTONS_X2, BUTTONS_Y1, BUTTONS_Y2)
		if hit != -1:
			if hit != menus.replay_focus and key == 0:
				key = 1
			_set_focus(hit)
			if (key == MenuScreen.KEY_SPACE_CODE or key == MenuScreen.KEY_ENTER_CODE) and hit >= ZOOM_BUTTON:
				key = _zoom_pan_key(hit)
		elif screen.hit_test(1, [PICTURE.position.x], [PICTURE.end.x], [PICTURE.position.y], [PICTURE.end.y]) == 0:
			if key == MenuScreen.KEY_ENTER_CODE or key == MenuScreen.KEY_SPACE_CODE:
				key = 0x63  # 'c'
		if key != 0 and SHORTCUTS.has(key):
			# handle_ingame_kb_shortcuts took it: run_game redraws the picture and panel
			if SHORTCUTS[key] != "t" or race.opponent != null:
				_view.replay_key(SHORTCUTS[key])
			_layout()
			continue
		if not _view.replay_stopped and key == 0:
			# loc_24140: playing, nothing pressed: the panel's position follows the race
			_layout()
			continue
		if _view.replay_stopped and (_lit == PLAY_BUTTON or _lit == FAST_BUTTON):
			_lit = STOP_BUTTON
		_layout()
		var turn := screen.input.held("replay_turn") or (menus.replay_focus == PAN_BUTTON and (screen.kbjoyflags & 0x30) != 0)
		if turn:
			if key in [MenuScreen.KEY_RIGHT_CODE, MenuScreen.KEY_LEFT_CODE, MenuScreen.KEY_UP_CODE, MenuScreen.KEY_DOWN_CODE]:
				_turn(key)
				continue
			if key != MenuScreen.KEY_PLUS_CODE and key != MenuScreen.KEY_MINUS_CODE:
				key = 0
		match key:
			MenuScreen.KEY_PLUS_CODE:
				_zoom(true)
			MenuScreen.KEY_MINUS_CODE:
				_zoom(false)
			MenuScreen.KEY_ENTER_CODE, MenuScreen.KEY_SPACE_CODE:
				var action := await _press(menus.replay_focus)
				if action != "":
					return action
			MenuScreen.KEY_ESC_CODE:
				var action := await _menu()
				if action != "":
					return action
			MenuScreen.KEY_LEFT_CODE:
				if LEFT[menus.replay_focus] <= BUTTON_COUNT[mode]:
					_set_focus(LEFT[menus.replay_focus])
			MenuScreen.KEY_RIGHT_CODE:
				_set_focus(RIGHT[menus.replay_focus])
			MenuScreen.KEY_UP_CODE:
				if menus.replay_focus == ZOOM_BUTTON:
					_zoom(true)
				else:
					_set_focus(UP[menus.replay_focus])
			MenuScreen.KEY_DOWN_CODE:
				if menus.replay_focus == ZOOM_BUTTON:
					_zoom(false)
				else:
					_set_focus(DOWN[menus.replay_focus])
		_layout()
	return "main_menu"


## Enter or Space on a button (loc_24334, off_24D20).
func _press(button: int) -> String:
	match button:
		FORWARD_BUTTON:
			await _sweep(true)
		BACK_BUTTON:
			await _sweep(false)
		FAST_BUTTON:
			_lit = FAST_BUTTON  # loop_game(2, 2), byte_449E6 3
			if _can_play():
				_view.replay_play(true)
		PLAY_BUTTON:
			_lit = PLAY_BUTTON  # loop_game(2, 3), byte_449E6 0
			if _can_play():
				_view.replay_play(false)
		STOP_BUTTON:
			_view.set_replay_stopped(true)
			_lit = STOP_BUTTON
		START_BUTTON:
			# loc_24CA6: stopped, lit for half a second, restore_gamestate(0), stop lit
			_view.set_replay_stopped(true)
			_lit = START_BUTTON
			_layout()
			if _can_play():
				_view.replay_to_start()
			await _wait(50)
			_lit = STOP_BUTTON
		MENU_BUTTON:
			return await _menu()
	_layout()
	return ""


## The replay's buffer is there to play (a drive left with Esc has none yet).
func _can_play() -> bool:
	return _view.race.rpl.size() >= _view.replay_recorded


## loc_24830 (>>), loc_24A28 (<<): while Enter or Space is held the bar's mark
## speeds along; then the race runs there ("wai" shown) and stands stopped.
func _sweep(forward: bool) -> void:
	_view.set_replay_stopped(true)
	_lit = FORWARD_BUTTON if forward else BACK_BUTTON
	var from := _view.replay_target
	var room := _view.replay_recorded - from if forward else from
	var acc := 20
	screen.timer_get_delta()
	while (screen.kbjoyflags & 0x30) != 0:
		var speed := mini(acc / 50 + 3, 100)
		await screen.frame()
		var delta := screen.timer_get_delta()
		acc += delta * speed
		if acc / 20 > room:
			acc = room * 20
		var at := from + acc / 20 if forward else from - acc / 20
		if forward:
			_layout(_view.race.state.game_frame, at)
		else:
			_layout(at, _view.race.state.game_frame)
		screen.input_checking(delta)
	if acc / 20 > room:
		acc = room * 20
	var steps := acc / 20
	_lit = STOP_BUTTON
	var target := mini(from + steps, _view.replay_recorded) if forward else from - steps
	if not forward and steps == 0:
		_layout()
		return
	_layout()
	_wait_text()
	var view := _view
	if _can_play():
		view.replay_restore(target)
		var total := target - view.race.state.game_frame
		while view.race.state.game_frame < target:
			for n in CATCH_UP_PER_FRAME:
				if view.race.state.game_frame >= target:
					break
				view.replay_step()
			var left := target - view.race.state.game_frame
			if forward:
				_layout(target, view.race.state.game_frame)
			else:
				_layout(target + (steps * left / total if total != 0 else 0), target)
			await screen.frame()
	view.replay_redraw = true
	screen.input_checking(1000)
	_clear_view_rows()
	_layout()


## The race's rows show the race again ("wai" goes once run_game draws).
func _clear_view_rows() -> void:
	screen.video.reset_clip()
	screen.video.show_layer(0, 0, 320, PANEL_TOP)


## GAME.PRE "wai" centred at row 0x64 (font_op2_alt, intro_draw_text).
func _wait_text() -> void:
	var text := Menus.text(_game_res, "wai")
	Menus.draw_shadowed(screen.video, screen.font, text, (320 - screen.font.text_width(text)) >> 1, 0x64, Dialog.DIALOG_FNT_COLOUR, 0)


func _wait(ticks: int) -> void:
	var waited := 0
	screen.timer_get_delta()
	while waited < ticks:
		await screen.frame()
		waited += screen.timer_get_delta()


## The zoom button (loc_24060): Up above its middle, Down below; the pan button
## (loc_24082): the arrow of the mouse's quarter from its middle (polarAngle).
func _zoom_pan_key(button: int) -> int:
	if button == ZOOM_BUTTON:
		return MenuScreen.KEY_UP_CODE if (BUTTONS_Y1[7] + BUTTONS_Y2[7]) >> 1 >= screen.mouse_y else MenuScreen.KEY_DOWN_CODE
	var dy := ((BUTTONS_Y1[8] + BUTTONS_Y2[8]) >> 1) - screen.mouse_y
	var dx := screen.mouse_x - ((BUTTONS_X1[8] + BUTTONS_X2[8]) >> 1)
	var quarter := ((BtoVm.polar_angle(dx, dy) + 0x80) & 0x3FF) >> 8
	return [MenuScreen.KEY_UP_CODE, MenuScreen.KEY_RIGHT_CODE, MenuScreen.KEY_DOWN_CODE, MenuScreen.KEY_LEFT_CODE][quarter]


## + and - (loc_2429C, loc_2426E): mode 3's height (word_44D20, 0-0x384 by
## 0x1E), else custom_camera_distance (0x78-0x5DC).
func _zoom(closer: bool) -> void:
	var cam := _view.race.camera
	if cam.mode == 3:
		if closer and cam.path_height < 0x384:
			cam.path_height += 0x1E
		elif not closer and cam.path_height > 0:
			cam.path_height -= 0x1E
	elif closer and cam.distance > 0x78:
		cam.distance -= 0x1E
	elif not closer and cam.distance < 0x5DC:
		cam.distance += 0x1E
	_view.replay_redraw = true


## Ctrl with an arrow (loc_2422A ...): the chase camera's azimuth by 0x10, its
## elevation by 0x10 within -0x100 and 0x100.
func _turn(key: int) -> void:
	var cam := _view.race.camera
	match key:
		MenuScreen.KEY_RIGHT_CODE:
			cam.azimuth += 0x10
		MenuScreen.KEY_LEFT_CODE:
			cam.azimuth -= 0x10
		MenuScreen.KEY_UP_CODE:
			if cam.elevation + 0x10 < 0x100:
				cam.elevation += 0x10
		MenuScreen.KEY_DOWN_CODE:
			if cam.elevation - 0x10 > -0x100:
				cam.elevation -= 0x10
	_view.replay_redraw = true


func _set_focus(f: int) -> void:
	menus.replay_focus = f


## run_game's replaybar_enabled, then loop_game(1, mark, cursor): the panel
## with the mark and cursor at those ticks; without it the race fills it all.
func _layout(mark: int = -1, cursor: int = -1) -> void:
	var on := _view.replay_bar_enabled()
	if not on:
		if _bar_shown:
			screen.video.reset_clip()
			screen.video.show_layer(0, PANEL_TOP, 320, 200 - PANEL_TOP)
			_bar_shown = false
			_drawn = []
		return
	_bar_shown = true
	var frame := _view.race.state.game_frame
	_draw(frame if mark < 0 else mark, frame if cursor < 0 else cursor)


## loop_game(1): the whole panel; the length LED shows game_recordedframes.
func _draw(mark: int, cursor: int) -> void:
	var video := screen.video
	video.reset_clip()
	var fps := _view.race.state.fps
	var recorded := _view.replay_recorded
	# loop_game sets the colour before switching to FONTLED, which keeps its own
	var led := Dialog.DIALOG_FNT_COLOUR if _view.fontled_recoloured else _fontled.colour()
	var before := _view.race.state.elapsed_time1  # the ticks the buffer has moved on by
	var shown := [mark, cursor, fps, recorded, led, before, _view.race.camera.mode, _lit, menus.replay_focus]
	if shown == _drawn:
		return
	# only the cursor time and the bar depend on the mark and the cursor
	var ticked := not _drawn.is_empty() and _drawn.slice(2) == shown.slice(2)
	_drawn = shown
	if ticked:
		_cursor_time(cursor, before, fps, led)
		_bar(mark, cursor, recorded)
		return
	_put("rply")
	video.text(_fontled, GameFont.format_time(recorded + before, fps, true), 0xD8, 0xBB, led, 0)
	_cursor_time(cursor, before, fps, led)
	_put(["rpic", "rpac", "rpmc", "rptc"][_view.race.camera.mode])
	_bar(mark, cursor, recorded)
	# unlit buttons first, then the lit one (the sprites overlap: bof2 covers
	# bon3's left edge)
	for i in 7:
		if i != _lit:
			_button(i)
	if _lit < 7:
		_button(_lit)
	if BUTTON_COUNT[_view.race.camera.mode] >= ZOOM_BUTTON:
		_put("zoom")
	if BUTTON_COUNT[_view.race.camera.mode] >= PAN_BUTTON:
		_put("pann")
	_focus_frame()


func _cursor_time(cursor: int, before: int, fps: int, led: int) -> void:
	screen.video.text(_fontled, GameFont.format_time(cursor + before, fps, true), 0x98, 0xBB, led, 0)


## 0x6E columns, a white block at the mark, a red frame at the cursor.
func _bar(mark: int, cursor: int, recorded: int) -> void:
	var at_mark := 0
	var at_cursor := 0
	if recorded != 0:
		at_mark = 0x6E * mark / recorded
		at_cursor = 0x6E * cursor / recorded
	screen.video.fill(0x9A, 0xB1, 0x74, 6, BAR_COLOUR)
	screen.video.fill(at_mark + 0x9A, 0xB1, 6, 6, Dialog.DIALOG_FNT_COLOUR)
	screen.video.frame(at_cursor + 0x9A, 0xB1, at_cursor + 0x9F, 0xB6, MARK_COLOUR)


## A button's picture: lit (bon) or not (bof).
func _button(i: int) -> void:
	_put(BUTTONS_ON[i] if i == _lit else BUTTONS_OFF[i])


func _focus_frame() -> void:
	var f: int = menus.replay_focus
	screen.video.frame(BUTTONS_X1[f], BUTTONS_Y1[f], BUTTONS_X2[f], BUTTONS_Y2[f], MARK_COLOUR)


## shape2d_op_unk: the shape at its own place.
func _put(id: String) -> void:
	if _shapes.has(id):
		screen.video.put_shape(_shapes[id])


## loc_24346: the Replay Menu, stopped first; the action, or "" to stay.
func _menu() -> String:
	_view.set_replay_stopped(true)
	_lit = STOP_BUTTON
	_layout()
	var race := _view.race
	var greyed := [0, 0, 0, 0, 0, 0, 0, 0]
	if not race.state.eval_replay:
		greyed[RETURN_TO_EVALUATION] = 1  # byte_43966 & 4: only while a replay from the evaluation plays
	if race.player.crash_state != 0:
		greyed[CONTINUE] = 1
	if _view.replay_recorded == 0 or race.state.elapsed_time1 != 0:
		greyed[SAVE] = 1
	var pick := await Dialog.show(screen, 2, true, Menus.text(_game_res, "men"), -1, -1, Dialog.BORDER_COLOUR, greyed, 0)
	await screen.check_input()
	match pick:
		RETURN_TO_EVALUATION:
			race.leave()  # loc_24748: update_crash_state(4, 0), byte_449DA 2 (run_game ends)
			return "evaluation"
		RESTART:
			return "restart"
		CONTINUE:
			if _view.replay_target != _view.replay_recorded and not race.state.continued:
				# loc_2445A: "con" asks before the replay after this point is dropped,
				# once: loc_2444C skips it when the race was continued before
				var r := await Dialog.show(screen, 2, true, Menus.text(_game_res, "con"), -1, -1, Dialog.GREY_COLOUR, [], 0)
				await screen.check_input()
				if r < 1:
					return ""
			return "continue"
		MAIN_MENU:
			race.leave()  # loc_24760: update_crash_state(4, 0), byte_43966 = 0 (no evaluation)
			return "main_menu"
		LOAD:
			if await _load():
				race.leave()  # as Main Menu: the main menu loads the replay
				return "main_menu"
		SAVE:
			await _save()
		DISPLAY_OPTIONS:
			# loc_24776: "mdo", in effect when run_game draws again; a plugin entry
			# with "stay" reopens it on that entry once the race shows its change
			var focus := 0
			while true:
				var off := [0, 0, 0, 0, 0]
				off[GRAPHICS_ITEM] = 1  # a deviation: no detail settings
				if race.opponent == null:
					off[FOLLOW_ITEM] = 1
				var entries := menus.display_options.duplicate()
				for entry: Dictionary in entries:
					off.append(1 if _greyed(entry) else 0)
				if focus >= DISPLAY_KEYS.size() and (focus >= off.size() or off[focus] != 0):
					focus = off.find(0)  # a stay entry greyed by its own run: not left focused
				var item := await Dialog.show(screen, 2, true, _display_text(Menus.text(_game_res, "mdo"), entries), -1, -1, Dialog.BORDER_COLOUR, off, focus)
				await screen.check_input()
				if item >= 0 and item < DISPLAY_KEYS.size() and DISPLAY_KEYS[item] != "":
					_view.replay_key(DISPLAY_KEYS[item])
				elif item >= DISPLAY_KEYS.size() and item - DISPLAY_KEYS.size() < entries.size():
					var picked: Dictionary = entries[item - DISPLAY_KEYS.size()]
					await menus.entry_run(picked, "run", [self])
					_drawn = []  # the entry was given the panel and may draw on it
					if picked.get("stay", false):
						_view.replay_redraw = true
						await screen.frame()
						await screen.frame()
						focus = item
						continue
				break
			_view.replay_redraw = true
	return ""  # Return to REPLAY, Esc, Load and Save REPLAY


## mdo's text plus a button per plugin entry, each line ended; mdo alone
## without entries.
func _display_text(mdo: String, entries: Array) -> String:
	if entries.is_empty():
		return mdo
	var out := mdo
	if not (out.ends_with("]") or out.ends_with("}")):
		out += "]"
	for entry: Dictionary in entries:
		var label: Variant = entry.get("label", "")
		out += "[%s]" % PluginsPage.fit(screen.font, str(menus.entry_call(entry, "label") if label is Callable else label))
	return out


## A plugin entry greyed: as it says, and always without a run Callable.
func _greyed(entry: Dictionary) -> bool:
	return menus.entry_greyed(entry)


## loc_2450A, Load REPLAY: never an evaluation after (byte_43966 0); the file
## dialog, then file_load_replay; true when it waits for the race to go.
func _load() -> bool:
	_view.race.state.eval_replay = false
	var picked := await FileSelect.run(screen, menus.main_res, str(_config.get("replay_dir", "")), ".rpl", Menus.text(menus.main_res, "rep"))
	_config["replay_dir"] = picked["path"]
	if not picked["ok"]:
		return false
	_config["replay_name"] = picked["name"]
	menus.waitflag = 0x96
	menus.show_waiting()
	_drawn = []  # the box is not restored and covers the panel's top rows
	await screen.frame()
	var replay := ReplayFile.load_file(FileSelect.file_path(screen.data_dir, str(picked["path"]), str(picked["name"]), ".rpl"))
	if replay != null and not replay.plugin_problem(menus.game.plugins).is_empty():
		_clear_view_rows()  # "Please Wait..." gone first (not in the original)
		_layout()
		await menus.replay_refused(replay)
		replay = null
	if replay != null and await menus.start_refused(replay.player_car, replay.track, replay.opponent_car_or_none()):
		_clear_view_rows()
		_layout()
		replay = null
	if replay != null:
		Menus.take_replay(_config, replay)
		_view = menus.game.load_replay(replay)
		menus.race_view = _view
		_lit = STOP_BUTTON
		_view.replay_ended = false
	_clear_view_rows()  # run_game draws the picture over "Please Wait..."
	_layout()
	return menus.replay_after_race != null


## loc_24630, Save REPLAY: asks until written or given up; an existing name
## asks "fex" (Rename/Save File/Esc), a failed write says "ser".
func _save() -> void:
	while true:
		var picked := await FileSelect.save(screen, menus.main_res, str(_config.get("replay_dir", "")), str(_config.get("replay_name", "")), Menus.text(menus.main_res, "rep"))
		_config["replay_dir"] = picked["path"]
		_config["replay_name"] = picked["name"]
		if not picked["ok"]:
			return
		# file_build_path and file_find (a DOS name matches in any case)
		var path := FileSelect.file_path(screen.data_dir, str(picked["path"]), str(picked["name"]), ".rpl")
		if path != "":
			var r := await Dialog.show(screen, 2, true, Menus.text(menus.main_res, "fex"), -1, -1, Dialog.GREY_COLOUR, [], 0)
			if r == -1:
				return
			if r == 0:
				continue
		else:
			path = FileSelect.folder(screen.data_dir, str(picked["path"])).path_join(str(picked["name"]) + ".rpl")
		var race := _view.race
		if ReplayFile.write_file(path, _config, _view.track, race.rpl, race.state.fps, _view.replay_recorded) == 0:
			# the plugins' sidecar (a stale one goes without sim or track plugins);
			# a sidecar that cannot be written takes the .RPL with it
			var versions := _view.race_plugins
			var names := menus.game.input.plugin_actions if not versions.is_empty() else PackedStringArray()
			if ReplayFile.write_sidecar(path, versions, names, race.rpl_bits, _view.replay_recorded, _view.track, _view.race_options, race.human_opponent) == OK:
				return
			if not SafeWrite.is_link(path):
				DirAccess.remove_absolute(path)
		await Dialog.show(screen, 1, true, Menus.text(menus.main_res, "ser"), -1, -1, Dialog.GREY_COLOUR, [], 0)
