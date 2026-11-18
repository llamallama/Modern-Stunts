class_name TrackEditor
extends RefCounted
## The track editor: load_tracks_menu_shapes (asmorig/seg009.asm, misnamed there), with
## preRender_icons, draw_2DtrackMap, sub_2C81C and sub_2C9B4 (seg009) and mouse_track_op (seg008).
## The track menu's "New/Edit Tracks" runs track_setup, then this.
##
## The 320x200 screen: the map (12 x 11 tiles of 16 pixels at (8, 4), scroll bars below and right),
## the piece box (6 x 6 at (0xDC, 0x24), TEDIT's "pbox" per category: 0 terrain, 1-10 pieces; 0xFF
## and 0xFE mark the right and lower halves of a two-tile piece), the category bar, the buttons
## Scenery, Load, Save, Clear and Exit, and the name of the piece under the cursor at (8, 0xC0). The
## icons are SDTEDIT's: a terrain picture ("flat" ... "gou8"), then the piece's mask (TEDIT "mnam")
## and-ed and its filling ("snam") or-ed over it.
##
## Keys: the arrows move the cursor (map or box), Home its view's corner, Space or Insert switch
## between map and box, Enter places the piece (again on the same tile: puts back what was there) or
## picks the box's piece or button, F1-F10 / + / - the category, Shift+F1 terrain, C checks the track
## (track_setup; on an error the cursor follows the path to where it breaks). The mouse: the cursor
## follows it over the map and the box, a click acts as Enter there and Space elsewhere, the bars drag.
## The keys are InputRouter's editor actions (its "editor" group before "menu" while the editor runs),
## remappable; with the default keys each gives its own code as above. Four of them have no key in
## the original and none by default: the scroll bars' steps (editor_scroll_left/right/up/down, codes
## from InputRouter.BIOS_END on), each as a click beside the bar's thumb (the map's view one tile on,
## the cursor with it), for devices (the controller plugin).
## Each change is checked by sub_2C81C: pieces that cannot stand on their terrain are taken off.
##
## td14 (items, then the skybox) and td15 (terrain, then the file's last byte) are kept as the
## original's buffers; config's track_data is the track afterwards (the race and the menu use it).
## A row index past the row tables (a two-tile piece on a malformed track's last row) reads row
## offset 0 (DEVIATION: the original reads the words beside trackrows / terrainrows).
## Plugin pieces (not in the original; TrackRegistry, only while plugins with pieces run): pages after
## the ten categories, one or more per category (the piece's, else its stand-in's), on the category
## bar, + and the bar's click (F1-F10 stay the ten). A plugin piece is a code below 0 (-1 - its index
## in _codes) in the box, _elem and the map's _placed (td14 index of its anchor -> code); td14 holds
## its stand-in, so sub_2C81C's terrain rules, sub_2C9B4 and track_setup (the C check's path) treat it
## as the stand-in, and a stand-in taken off or replaced takes the piece with it (_set_item). Its icon
## is the plugin's (transparent pixels show the terrain) or the stand-in's; its name is its label.
## Save writes the .TRX beside the .TRK (or removes it); the editor is not entered with, and Load
## does not load, a track whose .TRX needs plugin pieces that are not here (Menus.track_refused).

## trackmenu2_buttons_* (dseg): the map's two bars, the category bar, the map, the box.
const BUTTONS_X1 := [9, 202, 220, 8, 220]
const BUTTONS_X2 := [199, 206, 315, 199, 315]
const BUTTONS_Y1 := [181, 4, 132, 4, 36]
const BUTTONS_Y2 := [187, 179, 139, 179, 187]
## word_3ECBE: F1-F10, categories 1-10.
const CATEGORY_KEYS := [0x3B00, 0x3C00, 0x3D00, 0x3E00, 0x3F00, 0x4000, 0x4100, 0x4200, 0x4300, 0x4400]
## byte_3ECFE / byte_3ED00: the column (Right) and row (Down) limits, map then box.
const RIGHT_LIMIT := [30, 6]
const DOWN_LIMIT := [29, 9]
## aEokenseie...: track_setup's and sub_2C81C's results as TEDIT text ids, three letters each.
const ERROR_IDS := "eokenseieemseedewwefuenpestejsejdeteewaefteat"
## aFlatlakelak1...: SDTEDIT's terrain pictures (tracksmenushapes1), one per terrain byte.
const TERRAIN_ICONS := "flatlakelak1lak2lak3lak4highgoungouwgousgouegou1gou2gou3gou4gou5gou6gou7gou8"
## The pieces' icons (snam / mnam entries, tracksmenushape2dunk / 2dunk2).
const ICON_COUNT := 0xBA
const BOX_STRIDE := 0x24
## word_407EC, word_407EE, word_407F0: the bevels' colours; word_407F2 the box cursor's xor.
const BEVEL_LIGHT := 11
const BEVEL_INNER := 9
const BEVEL_DARK := 1
const CURSOR_XOR := 12
const GRAPH_COLOUR := 1  # performGraphColor
## timer_get_counter_unk(10) in the path walk: 10 ticks of the 100 Hz timer.
const WALK_STEP_USEC := 100000
const FILE_BYTES := 0x70A
const MAP_BYTES := 0x385

var screen: MenuScreen
var menus: Menus
var _tedit: ResFile
var _terrain_icons: Array[StuntsSprite] = []
var _crs: Array[StuntsSprite] = []  # tracksmenushapes2: the cursor's frames by tile span
var _ucr: Array[StuntsSprite] = []  # tracksmenushapes3: the screen under the cursor
var _fill: Array[StuntsSprite] = []
var _mask: Array[StuntsSprite] = []
var _cursor_wnd: Array[Bitmap8] = []  # var_172 ...: the cursor with its piece, by tile span
var _pbox := PackedByteArray()
var _tnam := PackedByteArray()
var _wnd: Bitmap8  # wndsprite
var _td14 := PackedByteArray()
var _td15 := PackedByteArray()
var _vm: BtoVm
## track_setup's results: track_pieces_counter, td21 / td22, byte_45D90 / byte_45E16.
var _pieces := 0
var _path_cols := PackedByteArray()
var _path_rows := PackedByteArray()
var _start_col := 0
var _start_row := 0
var _config: Dictionary

# load_tracks_menu_shapes' locals
var _elem_cache := PackedInt32Array()  # var_162 (ints: a plugin piece's code is below 0)
var _terr_cache := PackedInt32Array()  # var_BE
var _last_col := 0xFF  # var_DA
var _last_row := 0  # var_C0
var _cat_drawn := 0xFF  # var_2C
var _redraw_map := 1  # var_32
var _redraw_bars := 1  # var_184
var _redraw_piece := 1  # var_A
var _blit_mode := -1  # var_36
var _running := 1  # var_188
var _cat := 1  # var_C6
var _check := 1  # var_30
var _name_width := 0  # var_38
var _palette := 0  # var_34
var _elem := 0  # var_190
var _path_step := 0  # var_18
var _pcol := 0  # var_18D
var _view_col := 0  # var_8
var _view_row := 0  # var_18C
var _view_col_drawn := 0  # var_17E
var _view_row_drawn := 0  # var_D8
var _name_shown := 0  # var_C2
var _error := 0  # var_12
var _col := 0  # var_18E
var _row := 0  # var_180
var _prow := 7  # var_17F
var _modified := 0  # var_D4
var _w := 1  # var_14
var _h := 1  # var_6
var _span := 0  # var_C4
var _name := 0  # var_182
var _prev := 0  # var_192
var _saved_elem := 0  # var_1E
# plugin pieces (see the header)
var _codes: Array[Dictionary] = []
var _piece_mask: Array[StuntsSprite] = []
var _piece_fill: Array[StuntsSprite] = []
var _pages: Array[PackedInt32Array] = []
var _placed := {}


func _init(owner: Menus) -> void:
	menus = owner
	screen = owner.screen


func run(config: Dictionary) -> void:
	_config = config
	var track := _load_track(config)
	if await menus.track_refused(track):
		return  # not in the original: its plugin pieces would be lost on Save
	_td14 = track.items.duplicate()
	_td14.append(track.skybox)
	_td15 = track.terrain.duplicate()
	_td15.append(track.tail)
	_vm = BtoVm.new()
	_track_setup()  # run_tracks_menu's, before the editor
	_load_resources()
	_load_plugin_pieces()
	_take_pieces(track)
	_elem_cache.resize(0x84)
	_elem_cache.fill(0xFF)
	_terr_cache.resize(0x84)
	_terr_cache.fill(0xFF)
	_col = _start_col
	_row = _start_row
	_wnd = Bitmap8.new()
	_wnd.clear(0)
	var groups := screen.input.menu_groups
	screen.input.menu_groups = PackedStringArray(["editor", "menu"])
	var font := screen.font
	CarMenu.draw_button(_wnd, font, Menus.text(_tedit, "bti"), 0xD9, 3, 0x66, 0x16, CarMenu.LIGHT, CarMenu.DARK, CarMenu.FACE, 0)
	EvalScreen.draw_bevel(_wnd, 5, 0, 0xCE, 0xBE, BEVEL_LIGHT, BEVEL_INNER, BEVEL_DARK)
	EvalScreen.draw_bevel(_wnd, 0xD9, 0x20, 0x66, 0x9E, BEVEL_LIGHT, BEVEL_INNER, BEVEL_DARK)
	CarMenu.draw_button(_wnd, font, Menus.text(_tedit, "bsc"), 0xDD, 0x8C, 0x5E, 0x0E, CarMenu.LIGHT, CarMenu.DARK, CarMenu.FACE, 0)
	CarMenu.draw_button(_wnd, font, Menus.text(_tedit, "blo"), 0xDD, 0x9C, 0x2E, 0x0E, CarMenu.LIGHT, CarMenu.DARK, CarMenu.FACE, 0)
	CarMenu.draw_button(_wnd, font, Menus.text(_tedit, "bsa"), 0xDD, 0xAC, 0x2E, 0x0E, CarMenu.LIGHT, CarMenu.DARK, CarMenu.FACE, 0)
	CarMenu.draw_button(_wnd, font, Menus.text(_tedit, "bcl"), 0x10D, 0x9C, 0x2E, 0x0E, CarMenu.LIGHT, CarMenu.DARK, CarMenu.FACE, 0)
	CarMenu.draw_button(_wnd, font, Menus.text(_tedit, "bex"), 0x10D, 0xAC, 0x2E, 0x0E, CarMenu.LIGHT, CarMenu.DARK, CarMenu.FACE, 0)
	while _running != 0:
		await _pass()
	screen.input.menu_groups = groups
	var bytes := _td14.duplicate()
	bytes.append_array(_td15)
	config["track_data"] = _with_pieces(Track.from_bytes(bytes))


## The track menu's: the config's track, a replay's, or from its file (an empty one if it cannot be read).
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


## SDTEDIT's pictures, TEDIT's tables and the cursor's windows.
func _load_resources() -> void:
	var shapes := Intro.load_shape2d(screen.data_dir, "sdtedit")
	_tedit = ResFile.load_file(screen.data_dir.path_join("TEDIT.PRE"))
	for i in TERRAIN_ICONS.length() / 4:
		_terrain_icons.append(shapes.get(TERRAIN_ICONS.substr(i * 4, 4), _blank(16, 16)))
	for i in 4:
		_crs.append(shapes.get("crs%d" % i, _blank(16, 16)))
		_ucr.append(shapes.get("ucr%d" % i, _blank(_crs[i].width, _crs[i].height)))
		_cursor_wnd.append(Bitmap8.new(_crs[i].width, _crs[i].height))
	_pbox = _tedit.chunks.get("pbox", PackedByteArray())
	_tnam = _tedit.chunks.get("tnam", PackedByteArray())
	var snam: PackedByteArray = _tedit.chunks.get("snam", PackedByteArray())
	var mnam: PackedByteArray = _tedit.chunks.get("mnam", PackedByteArray())
	for i in ICON_COUNT:
		_fill.append(shapes.get(snam.slice(i * 4, i * 4 + 4).get_string_from_ascii(), _blank(16, 16)))
		_mask.append(shapes.get(mnam.slice(i * 4, i * 4 + 4).get_string_from_ascii(), _blank(16, 16, 0xFF)))


static func _blank(w: int, h: int, v := 0) -> StuntsSprite:
	var s := StuntsSprite.new()
	s.width = w
	s.height = h
	s.pixels.resize(w * h)
	s.pixels.fill(v)
	return s


## One pass of the editor's loop (loc_2A720 to loc_2BE3A).
func _pass() -> void:
	if _redraw_piece != 0 or _cat_drawn != _cat:
		_w = 1
		_h = 1
		_span = 0
		if _cat != 0:
			match _multi(_elem):
				1:
					_h = 2
					_span = 1
				2:
					_span = 2
					_w = 2
				3:
					_w = 2
					_h = 2
					_span = 3
	if _palette == 0:
		if _col == 0x1D and _w == 2:
			_col -= 1
		if _row == 0x1D and _h == 2:
			_row -= 1
		while _col - _view_col + _w > 12:
			_view_col += 1
		while _col < _view_col:
			_view_col -= 1
		while _row - _view_row + _h > 11:
			_view_row += 1
		while _row < _view_row:
			_view_row -= 1
		if _view_col != _view_col_drawn or _view_row != _view_row_drawn:
			_view_col_drawn = _view_col
			_view_row_drawn = _view_row
			_redraw_map = 1
			_redraw_bars = 1
	if _cat_drawn != _cat:
		_redraw_piece = 1
		_cat_drawn = _cat
		while true:
			var v := _box(_prow, _pcol)
			if v < 0xFE:
				break
			if v == 0xFF:
				_pcol -= 1
			else:
				_prow -= 1
		_pre_render_icons(_cat)
		if _cat == 0:
			await _track_op(_wnd, 0, 0xDD, 0x5F, 0x85, 5, 0, 1, 1)
		else:
			await _track_op(_wnd, 0, 0xDD, 0x5F, 0x85, 5, _cat - 1, 1, _cat_total())
	if _check != 0:
		_check = 0
		_error = _validate()
	if _redraw_map != 0 or _redraw_piece != 0:
		if _redraw_map != 0:
			_redraw_map = 0
			if _redraw_bars != 0:
				_redraw_bars = 0
				await _track_op(_wnd, 0, 9, 0xC0, 0xB5, 5, _view_col, 0xC, 0x1E)
				await _track_op(_wnd, 0, 0xCA, 5, 4, 0xB0, _view_row, 0xB, 0x1E)
			_wnd.set_clip(8, 0xC8, 4, 0xB3)
			_draw_map(_view_col, _view_row)
			_wnd.set_clip(0, 320, 0, 200)
		if _redraw_piece != 0:
			_redraw_piece = 0
			var cw := _cursor_wnd[_span]
			if _cat == 0:
				cw.put_shape_at(_terrain_icon(_elem), 0, 0)
				CarMenu._line(cw, 1, 0, 0xF, 0, GRAPH_COLOUR)
				CarMenu._line(cw, 1, 0xE, 0xF, 0xE, GRAPH_COLOUR)
				CarMenu._line(cw, 1, 0, 1, 0xE, GRAPH_COLOUR)
				CarMenu._line(cw, 0xF, 0, 0xF, 0xE, GRAPH_COLOUR)
			else:
				cw.put_shape_at(_crs[_span], 0, 0)
				if _elem != 0:
					cw.and_shape(_mask_of(_elem), 0, 0, false)
					cw.or_shape(_fill_of(_elem), 0, 0, false)
		await screen.blit_to_video(_wnd, _blit_mode)
		_blit_mode = -2
		_name_shown = 0xFF
	# loc_2AB0E: the cursor's rectangle and the name under it
	var video := screen.video
	var cur_w := 0  # var_2E
	var cur_h := 0  # var_1A
	var cx := 0  # var_CA
	var cy := 0  # var_DC
	if _palette == 0:
		cur_w = _w << 4
		cur_h = _h << 4
		cx = ((_col - _view_col) << 4) + 8
		cy = ((_row - _view_row) << 4) + 4
		_name = _shown(_trk(_row) + _col)
		match _name:
			0xFD:
				_name = _shown(_trk(_row - 1) + _col - 1)
			0xFE:
				_name = _shown(_trk(_row - 1) + _col)
			0xFF:
				_name = _shown(_trk(_row) + _col - 1)
	else:
		cur_w = 0x10
		cur_h = 0x10
		cy = (_prow << 4) + 0x24
		if _prow == 6:
			cx = 0xDC
			cur_h = 8
			cur_w = 0x60
		elif _prow == 7:
			cy -= 8
			_pcol = 0
			cx = 0xDC
			cur_w = 0x60
			_name = 0
		elif _prow > 7:
			cy -= 8
			_pcol = 0 if _pcol < 3 else 3
			cx = (_pcol << 4) + 0xDC
			cur_w = 0x30
			_name = 0
		else:
			cx = (_pcol << 4) + 0xDC
			if _prow < 5 and _box(_prow, _pcol + 6) == 0xFE:
				cur_h = 0x20
			if _pcol < 5 and _box(_prow, _pcol + 1) == 0xFF:
				cur_w = 0x20
			_name = _box(_prow, _pcol)
			if _name >= 0xFD:
				_name = 0
		if _cat == 0:
			_name = 0
	if _name != _name_shown:
		var text := str(_codes[-1 - _name]["label"]) if _name < 0 else Menus.text(_tedit, _tnam.slice(_name * 3, _name * 3 + 3).get_string_from_ascii())
		var width := screen.font.text_width(text)
		video.text(screen.font, text, 8, 0xC0, Dialog.DIALOG_FNT_COLOUR, 0)
		if _name_width > width:
			video.fill(width + 8, 0xC0, _name_width - width, 8, 0)
		_name_width = width
		_name_shown = _name
	if _error != 0:
		await Dialog.show(screen, 1, true, _error_text(_error), -1, -1, GRAPH_COLOUR)
		_error = 0
	# loc_2AE36: the cursor blinks every 15 ticks until a key or the mouse does something
	var blink := 0x63  # var_3A
	var shown := 0  # var_CC
	var mode := _palette  # var_16
	if _palette == 0:
		video.read_shape(_ucr[_span], cx, cy)
	var key := 0  # var_C8
	while true:
		if blink > 0xF:
			if _palette == 0:
				if shown != 0:
					video.put_shape_at(_ucr[_span], cx, cy)
				else:
					video.put_shape_at(_shape_of(_cursor_wnd[_span]), cx, cy)
			else:
				_xor_frame(video, cx, cy - 1, cx + cur_w, cy + cur_h - 1)
			shown ^= 1
			blink = 0
		await screen.frame()
		var delta := screen.timer_get_delta()
		blink += delta
		key = screen.input_checking(delta)
		var hit := screen.hit_test(5, BUTTONS_X1, BUTTONS_X2, BUTTONS_Y1, BUTTONS_Y2)
		if hit != -1:
			key = await _hit(hit, key)
			if key == 1:
				_last_col = 0xFF
		if key == 0 and _path_step != 0:
			key = 1
		if key != 0:
			break
	if _path_step != 0:
		await _walk_wait()
	if shown != 0:
		if mode != 0:
			_xor_frame(video, cx, cy - 1, cx + cur_w, cy + cur_h - 1)
		else:
			video.put_shape_at(_ucr[_span], cx, cy)
	if _path_step != 0:
		# the path shown piece by piece; a key or the box ends it at its last piece
		if key != 1 or _palette != 0:
			_path_step = _pieces - 1
		_col = _path_cols[_path_step]
		_row = _path_rows[_path_step]
		_elem = _shown(_trk(_row) + _col)
		_redraw_map = 1
		_redraw_piece = 1
		_path_step += 1
		if _path_step >= _pieces:
			_elem = _saved_elem
			_path_step = 0
		return
	_path_step = 0
	for i in CATEGORY_KEYS.size():
		if CATEGORY_KEYS[i] == key:
			_cat = i + 1
			key = 0
			break
	match key:
		0x63, 0x43:
			await _check_track()
		MenuScreen.KEY_ENTER_CODE:
			await _enter()
			await screen.check_input()
		MenuScreen.KEY_SPACE_CODE, MenuScreen.KEY_INSERT_CODE:
			_palette ^= 1
		0x2B:
			_next_category()
		0x2D:
			_prev_category()
		MenuScreen.KEY_LEFT_CODE:
			_left()
		MenuScreen.KEY_RIGHT_CODE:
			_right()
		MenuScreen.KEY_UP_CODE:
			_up()
		MenuScreen.KEY_DOWN_CODE:
			_down()
		MenuScreen.KEY_HOME_CODE:
			_home()
		MenuScreen.KEY_SHIFT_F1_CODE:
			_cat = 0
			_elem = 0
		InputRouter.SCROLL_LEFT_CODE, InputRouter.SCROLL_RIGHT_CODE, InputRouter.SCROLL_UP_CODE, InputRouter.SCROLL_DOWN_CODE:
			_scroll(key)


## A scroll bar's step without the mouse (editor_scroll_*): as _hit's bars after a click beside the
## thumb, the view one tile on and the cursor with it, on the map; it stops where the view shows the
## map's last column or row (the mouse's goes on to total - 1, past the map).
func _scroll(code: int) -> void:
	_palette = 0
	_last_col = 0xFF
	match code:
		InputRouter.SCROLL_LEFT_CODE:
			if _view_col != 0:
				_view_col -= 1
				_col -= 1
		InputRouter.SCROLL_RIGHT_CODE:
			if 0x1E - 12 > _view_col:
				_view_col += 1
				_col += 1
		InputRouter.SCROLL_UP_CODE:
			if _view_row != 0:
				_view_row -= 1
				_row -= 1
		InputRouter.SCROLL_DOWN_CODE:
			if 0x1E - 11 > _view_row:
				_view_row += 1
				_row += 1


## The mouse over rectangle `hit` (loc_2AF70 ... loc_2B2A6); returns var_C8.
func _hit(hit: int, key: int) -> int:
	match hit:
		0:
			if screen.mouse_buttons & 3:
				_palette = 0
				var p := await _track_op(screen.video, 1, 9, 0xC0, 0xB5, 5, _view_col, 0xC, 0x1E)
				_col += p - _view_col
				_view_col = p
				key = 1
		1:
			if screen.mouse_buttons & 3:
				_palette = 0
				var p := await _track_op(screen.video, 1, 0xCA, 5, 4, 0xB0, _view_row, 0xB, 0x1E)
				_row += p - _view_row
				_view_row = p
				key = 1
		2:
			if _palette != 1 or _prow != 6:
				_palette = 1
				_prow = 6
				key = 1
			if screen.mouse_buttons & 3:
				_cat = await _track_op(screen.video, 1, 0xDD, 0x5F, 0x85, 5, _cat - 1, 1, _cat_total()) + 1
				key = 1
		3:
			var col := _trunc_div(screen.mouse_x - 8, 16)
			var row := _trunc_div(screen.mouse_y - 4, 16)
			if _cat != 0:
				if row == 10 and (_multi(_elem) & 1):
					row -= 1
				if col == 11 and (_multi(_elem) & 2):
					col -= 1
			col += _view_col
			row += _view_row
			if _palette != 0 or col != _col or row != _row:
				_palette = 0
				_col = col
				_row = row
				key = 1
			if key == MenuScreen.KEY_SPACE_CODE:
				key = MenuScreen.KEY_ENTER_CODE
		4:
			var col := _trunc_div(screen.mouse_x - 0xDC, 16)
			var row := _trunc_div(screen.mouse_y - 0x24, 16)
			if row < 6:
				if _box(row, col) == 0xFE:
					row -= 1
				if _box(row, col) == 0xFF:
					col -= 1
			else:
				row = _trunc_div(screen.mouse_y - 0x1C, 16)
				if row == 7 or col < 3:
					col = 0
				else:
					col = 3
			if _palette == 0 or col != _pcol or row != _prow:
				_pcol = col
				_prow = row
				_palette = 1
				key = 1
			if key == MenuScreen.KEY_SPACE_CODE:
				key = MenuScreen.KEY_ENTER_CODE
	return key


## 'C' (loc_2B3EA): track_setup and its result; on an error past "no start" the cursor follows the path.
func _check_track() -> void:
	var si := _track_setup()
	await Dialog.show(screen, 1, true, _error_text(si), -1, -1, GRAPH_COLOUR)
	if si > 1:
		_palette = 0
		if _pieces == 0:
			_col = _start_col
			_row = _start_row
		else:
			_col = _path_cols[0]
			_row = _path_rows[0]
			_saved_elem = _elem
			_elem = _shown(_trk(_row) + _col)
			_path_step = 1
			_redraw_piece = 1
	await screen.check_input()


## Enter (loc_2B49A): in the box picks the piece or presses the button, on the map places the piece.
func _enter() -> void:
	if _palette != 0:
		if _prow < 6:
			_elem = _box(_prow, _pcol)
			if _cat != 0:
				if (_multi(_elem) & 1) and _row - _view_row == 0xA:
					_row -= 1
				if (_multi(_elem) & 2) and _col - _view_col == 0xB:
					_col -= 1
			_redraw_piece = 1
			_palette = 0
			return
		_check = 1
		if _prow == 6:
			_cat += 1
			if _cat > _cat_total():
				_cat = 1
		elif _prow == 7:
			var r := await Dialog.show(screen, 2, true, Menus.text(_tedit, "mss"), -1, -1, Dialog.BORDER_COLOUR, [], _td14[0x384])
			if r != -1 and r != 5:
				_td14[0x384] = r
				_redraw_map = 1
				_modified = 1
		elif _prow == 8 and _pcol != 0:
			var r := await Dialog.show(screen, 2, true, Menus.text(_tedit, "men"), -1, -1, Dialog.BORDER_COLOUR)
			if r != -1 and r != 5:
				for i in 0x384:
					_td14[i] = 0
				_placed.clear()
				var ter: PackedByteArray = _tedit.chunks.get("ter%d" % r, PackedByteArray())
				for i in mini(MAP_BYTES, ter.size()):
					_td15[i] = ter[i]
				_config["track"] = ""
				_config["track_file"] = ""
				_redraw_map = 1
				_modified = 1
		elif _prow == 8:
			if _modified != 0:
				var si := await Dialog.show(screen, 2, true, Menus.text(_tedit, "chl"), -1, -1, GRAPH_COLOUR)
				if si == 0:
					await _save()
					return
			_redraw_map = 1
			var picked := await FileSelect.run(screen, menus.main_res, str(_config["track_dir"]), ".trk", Menus.text(menus.main_res, "trk"))
			_config["track_dir"] = picked["path"]
			var path := FileSelect.file_path(screen.data_dir, str(picked["path"]), str(picked["name"]), ".trk") if picked["ok"] else ""
			# its .TRX (not in the original): a track needing plugin pieces that are not here is not loaded
			var side := Track.new()
			if path != "":
				side.read_sidecar(path)
			var refused: bool = await menus.track_refused(side)
			if picked["ok"] and not refused:
				_config["track"] = picked["name"]
				_config["track_file"] = path
				var bytes := FileAccess.get_file_as_bytes(path)
				for i in mini(bytes.size(), MAP_BYTES * 2):
					if i < MAP_BYTES:
						_td14[i] = bytes[i]
					else:
						_td15[i - MAP_BYTES] = bytes[i]
				_take_pieces(side)
				_track_setup()
				_palette = 0
				_row = _start_row
				_col = _start_col
				_modified = 0
				_redraw_map = 1
		elif _pcol == 0:
			await _save()
		else:
			if _modified != 0:
				var si := await Dialog.show(screen, 2, true, Menus.text(_tedit, "chx"), -1, -1, GRAPH_COLOUR)
				if si == 0:
					await _save()
					return
			_running = 0
		return
	# loc_2B8EE: the map
	if _cat == 0:
		if _col == _last_col and _row == _last_row:
			var t := _elem
			_elem = _prev
			_prev = t
			_redraw_piece = 1
		else:
			_prev = _terr(_ter(_row) + _col)
			_last_col = _col
			_last_row = _row
		_set_terr(_ter(_last_row) + _last_col, _elem)
		_modified = 1
		_check = 1
		_redraw_map = 1
		return
	if (_multi(_elem) & 1) and _row > 0x1C:
		return
	if (_multi(_elem) & 2) and _col > 0x1C:
		return
	if _col == _last_col and _row == _last_row:
		var t := _elem
		_elem = _prev
		_prev = t
		_redraw_piece = 1
	else:
		_prev = _shown(_trk(_row) + _col)
		if _prev >= 0xFD:
			_prev = 0
		_last_col = _col
		_last_row = _row
	var at := _trk(_last_row) + _last_col
	_set_item(at, _elem)
	_modified = 1
	_check = 1
	_redraw_map = 1
	match _multi(_elem):
		1:
			_set_item(_trk(_last_row + 1) + _last_col, 0xFE)
		2:
			_set_item(at + 1, 0xFF)
		3:
			_set_item(at + 1, 0xFF)
			_set_item(_trk(_last_row + 1) + _last_col, 0xFE)
			_set_item(_trk(_last_row + 1) + _last_col + 1, 0xFD)


## Save (loc_2B766): the name asked until it is written or given up; an existing file is asked about.
func _save() -> void:
	var state := 0  # var_176
	while state == 0:
		_redraw_map = 1
		var r := await FileSelect.save(screen, menus.main_res, str(_config["track_dir"]), str(_config["track"]), Menus.text(menus.main_res, "trk"))
		_config["track_dir"] = r["path"]
		_config["track"] = r["name"]
		var path := ""
		if not r["ok"]:
			state = 0xFF
		else:
			path = FileSelect.file_path(screen.data_dir, str(r["path"]), str(r["name"]), ".trk")
			state = 1
			if path != "":
				var si := await Dialog.show(screen, 2, true, Menus.text(menus.main_res, "fex"), -1, -1, GRAPH_COLOUR)
				if si == -1:
					state = 0xFF
				elif si == 0:
					state = 0
			else:
				path = FileSelect.folder(screen.data_dir, str(r["path"])).path_join(str(r["name"]) + ".TRK")
		if state == 1:
			var f := FileAccess.open(path, FileAccess.WRITE)
			if f != null:
				var bytes := _td14.duplicate()
				bytes.append_array(_td15)
				f.store_buffer(bytes.slice(0, FILE_BYTES))
				f.close()
				if _with_pieces(Track.new()).write_sidecar(path) != OK:  # the .TRX, or none (not in the original)
					await Dialog.show(screen, 1, true, Menus.text(menus.main_res, "ser"), -1, -1, GRAPH_COLOUR)
					state = 0
					continue
				_config["track_file"] = path
				HighScores.new().write_empty(HighScores.file_for(screen.data_dir, str(r["path"]), str(r["name"])))
				_modified = 0
			else:
				await Dialog.show(screen, 1, true, Menus.text(menus.main_res, "ser"), -1, -1, GRAPH_COLOUR)
				state = 0


func _next_category() -> void:
	if _cat < _cat_total():
		_cat += 1


func _prev_category() -> void:
	if _cat > 1:
		_cat -= 1


## Up (loc_2BB82).
func _up() -> void:
	if (_prow if _palette != 0 else _row) == 0:
		return
	_last_col = 0xFF
	if _palette == 0:
		_row -= 1
		return
	_prow -= 1
	if _prow < 6:
		_step_back()


## Down (loc_2BC06).
func _down() -> void:
	if (_prow if _palette != 0 else _row) >= DOWN_LIMIT[_palette]:
		return
	_last_col = 0xFF
	if _palette == 0:
		_row += 1
		return
	_prow += 1
	if _prow < 6:
		var v := _box(_prow, _pcol)
		if v == 0xFF:
			_pcol -= 1
		elif v == 0xFE:
			_prow += 1


## Left (loc_2BC8A); on the category bar the category before.
func _left() -> void:
	if _palette != 0 and _prow == 6:
		_prev_category()
		return
	if (_pcol if _palette != 0 else _col) == 0:
		return
	_last_col = 0xFF
	if _palette == 0:
		_col -= 1
		return
	_pcol -= 1
	if _prow > 5:
		_pcol = 0
	else:
		_step_back()


## Right (loc_2BD20); on the category bar the next category. Over a piece's other half in one step.
func _right() -> void:
	if _palette != 0 and _prow == 6:
		_next_category()
		return
	var step := 1
	if _palette != 0:
		if _prow > 5:
			step = 3
		else:
			while _pcol + step < RIGHT_LIMIT[1]:
				var v := _box(_prow, _pcol + step)
				if v < 0xFE:
					break
				if v == 0xFF:
					step += 1
				else:
					_prow -= 1
	if (_pcol if _palette != 0 else _col) + step >= RIGHT_LIMIT[_palette]:
		return
	_last_col = 0xFF
	if _palette != 0:
		_pcol += step
	else:
		_col += step


## Home (loc_2BB46): the view's top left; there already, the map's.
func _home() -> void:
	if _palette != 0:
		_prow = 0
		_pcol = 0
		return
	if _row == _view_row and _col == _view_col:
		_view_col = 0
		_view_row = 0
	_row = _view_row
	_col = _view_col


## The box cursor moved off a piece's other half onto the piece (loc_2BBD3).
func _step_back() -> void:
	while true:
		var v := _box(_prow, _pcol)
		if v < 0xFE:
			return
		if v == 0xFF:
			_pcol -= 1
		else:
			_prow -= 1


## preRender_icons(category): the box's 6 x 6 icons into the window (terrain pictures for category
## 0, else the pieces on flat ground).
func _pre_render_icons(cat: int) -> void:
	for row in 6:
		for col in 6:
			var v := _box_at(cat, row, col)
			var x := (col << 4) + 0xDC
			var y := (row << 4) + 0x24
			if cat == 0:
				_wnd.put_shape_at(_terrain_icon(v), x, y)
				continue
			if v >= 0xFD:
				continue
			var flat := _terrain_icons[0]
			_wnd.put_shape_at(flat, x, y)
			match _multi(v):
				1:
					_wnd.put_shape_at(flat, x, y + 16)
				2:
					_wnd.put_shape_at(flat, x + 16, y)
				3:
					_wnd.put_shape_at(flat, x + 16, y)
					_wnd.put_shape_at(flat, x, y + 16)
					_wnd.put_shape_at(flat, x + 16, y + 16)
			_wnd.and_shape(_mask_of(v), x, y, false)
			_wnd.or_shape(_fill_of(v), x, y, false)


## draw_2DtrackMap(col, row, var_162, var_BE): the 12 x 11 tiles from (col, row) into the window,
## a tile only when its piece or terrain differs from what the caches say is there.
func _draw_map(col0: int, row0: int) -> void:
	for vr in 11:
		for vc in 12:
			var row := row0 + vr
			var col := col0 + vc
			var c := _shown(_trk(row) + col)
			var a := _terr(_ter(row) + col)
			var k := vr * 12 + vc
			var x := (vc << 4) + 8
			var y := (vr << 4) + 4
			if c >= 0xFD and (vr == 0 or vc == 0):
				# a piece's other half at the view's edge: the piece drawn from off the view
				_elem_cache[k] = 0xFF
				if c == 0xFF and vc == 0:
					_wnd.put_at(_terrain_icon(a), x, y)
					_wnd.put_at(_terrain_icon(_terr(_ter(row + 1) + col)), x, y + 16)
					var p := _shown(_trk(row) + col - 1)
					_wnd.and_shape(_mask_of(p), x - 16, y, true)
					_wnd.or_shape(_fill_of(p), x - 16, y, true)
				elif c == 0xFE and vr == 0:
					_wnd.put_at(_terrain_icon(a), x, y)
					_wnd.put_at(_terrain_icon(_terr(_ter(row) + col + 1)), x + 16, y)
					var p := _shown(_trk(row - 1) + col)
					_wnd.and_shape(_mask_of(p), x, y - 16, true)
					_wnd.or_shape(_fill_of(p), x, y - 16, true)
				elif c == 0xFD and vr == 0 and vc == 0:
					_wnd.put_at(_terrain_icon(a), x, y)
					var p := _shown(_trk(row - 1) + col - 1)
					_wnd.and_shape(_mask_of(p), x - 16, y - 16, true)
					_wnd.or_shape(_fill_of(p), x - 16, y - 16, true)
				continue
			if c == 0:
				if _elem_cache[k] == 0 and _terr_cache[k] == a:
					continue
				_wnd.put_shape_at(_terrain_icon(a), x, y)
				_elem_cache[k] = 0
				_terr_cache[k] = a
			elif c < 0xFD:
				if _elem_cache[k] == c and _terr_cache[k] == a:
					continue
				_elem_cache[k] = c
				_terr_cache[k] = a
				_wnd.put_shape_at(_terrain_icon(a), x, y)
				var m := _multi(c)
				if m == 0:
					_wnd.and_shape(_mask_of(c), x, y, false)
					_wnd.or_shape(_fill_of(c), x, y, false)
					continue
				if m == 1:
					_wnd.put_at(_terrain_icon(_terr(_ter(row + 1) + col)), x, y + 16)
				elif m == 2:
					_wnd.put_at(_terrain_icon(_terr(_ter(row) + col + 1)), x + 16, y)
				elif m == 3:
					_wnd.put_at(_terrain_icon(_terr(_ter(row) + col + 1)), x + 16, y)
					_wnd.put_at(_terrain_icon(_terr(_ter(row + 1) + col)), x, y + 16)
					_wnd.put_at(_terrain_icon(_terr(_ter(row + 1) + col + 1)), x + 16, y + 16)
				else:
					continue
				_wnd.and_shape(_mask_of(c), x, y, true)
				_wnd.or_shape(_fill_of(c), x, y, true)
			else:
				_elem_cache[k] = 0xFF
				_terr_cache[k] = 0xFF


## sub_2C81C: the pieces that cannot stand where they are taken off (water: only bridges and the
## like; slopes: what subst_hillroad_track accepts; other hills: nothing). Returns 0, or 0xC, 0xD or
## 0xE for the last kind taken off.
func _validate() -> int:
	_tidy()
	var err := 0
	for row in 30:
		for col in 30:
			var t := _terr(_ter(row) + col)
			var e := _item(_trk(row) + col)
			if e == 0 or t == 0 or t == 6:
				continue
			if t >= 1 and t <= 5:
				if e == 0xFF:
					e = _item(_trk(row) + col - 1)
				elif e == 0xFE:
					e = _item(_trk(row - 1) + col)
				elif e == 0xFD:
					e = _item(_trk(row - 1) + col - 1)
				if (e >= 0x22 and e <= 0x23) or (e >= 0x67 and e <= 0x6C) or (e >= 0xAB and e <= 0xAE):
					continue
				_set_item(_trk(row) + col, 0)
				err = 0xC
			elif t >= 7 and t <= 0xA:
				if (_vm.substitute_hill_road(t, e) & 0xFF) != 0:
					continue
				_set_item(_trk(row) + col, 0)
				err = 0xD
			else:
				err = 0xE
				_set_item(_trk(row) + col, 0)
	if err != 0:
		_tidy()
	return err


## sub_2C9B4: other halves without their piece taken off, and pieces whose other halves are
## missing or taken by another piece.
func _tidy() -> void:
	var claimed := PackedByteArray()
	claimed.resize(0x384 + 2)
	for row in 30:
		for col in 30:
			var at := _trk(row) + col
			var below := _trk(row + 1) + col
			var e := _item(at)
			if e == 0:
				continue
			if e >= 0xFD:
				if claimed[at] == 0:
					_set_item(at, 0)
				continue
			match _multi(e):
				1:
					if claimed[below] != 0 or _item(below) != 0xFE:
						_set_item(at, 0)
					else:
						claimed[below] = 1
				2:
					if claimed[at + 1] != 0 or _item(at + 1) != 0xFF:
						_set_item(at, 0)
					else:
						claimed[at + 1] = 1
				3:
					if claimed[below + 1] + claimed[at + 1] + claimed[below] != 0:
						_set_item(at, 0)
					elif _item(at + 1) == 0xFF and _item(below) == 0xFE and _item(below + 1) == 0xFD:
						claimed[at + 1] = 1
						claimed[below] = 1
						claimed[below + 1] = 1
					else:
						_set_item(at, 0)


## mouse_track_op(op, x, w, y, h, pos, visible, total): a scroll bar (horizontal when wider than
## tall) with a thumb for `visible` of `total`; op 0 draws it, op 1 follows the mouse (a click
## beside the thumb steps once when the button is let go, the thumb is dragged while it is held).
## Returns the position.
func _track_op(b: Bitmap8, op: int, x: int, w: int, y: int, h: int, pos: int, visible: int, total: int) -> int:
	var horizontal := w > h
	var length := w if horizontal else h  # var_6
	var s := ((length - 1) * pos * 4) / (total * 4)
	var e := ((pos + visible) * (length - 1) * 4) / (total * 4)
	var size := e - s  # var_12
	if op == 0:
		_draw_bar(b, horizontal, x, w, y, h, s, size)
		return pos
	if op != 1:
		return pos
	var m := (screen.mouse_x - x) if horizontal else (screen.mouse_y - y)  # var_4
	var at := 0  # var_2
	if m < s or m > e:
		while true:
			await screen.frame()
			screen.input_checking(screen.timer_get_delta())
			if (screen.mouse_buttons & 3) == 0:
				break
		if m < s:
			if pos != 0:
				pos -= 1
		elif total - 1 > pos:
			pos += 1
	else:
		pos = -1
		var last := s  # var_C
		while true:
			await screen.frame()
			screen.input_checking(screen.timer_get_delta())
			var now := (screen.mouse_x - x) if horizontal else (screen.mouse_y - y)
			at = now - m + s
			if at < 0:
				at = 0
			elif at + size > length - 1:
				at = length - size - 1
			if at != last:
				last = at
				_draw_bar(b, horizontal, x, w, y, h, at, size)
			if (screen.mouse_buttons & 3) == 0:
				break
	if pos == -1:
		pos = ((_trunc_div(length / total, 2) + at) * total) / length
	s = ((length - 1) * pos * 4) / (total * 4)
	e = ((pos + visible) * (length - 1) * 4) / (total * 4)
	_draw_bar(b, horizontal, x, w, y, h, s, e - s)
	return pos


static func _draw_bar(b: Bitmap8, horizontal: bool, x: int, w: int, y: int, h: int, at: int, size: int) -> void:
	b.fill(x, y, w, h, 0)
	if horizontal:
		b.fill(x + at, y, size, h, Dialog.DIALOG_FNT_COLOUR)
	else:
		b.fill(x, y + at, w, size, Dialog.DIALOG_FNT_COLOUR)


## sub_3702E(x1, y1, x2, y2, colour): a rectangle's outline xor-ed in.
static func _xor_frame(b: Bitmap8, x1: int, y1: int, x2: int, y2: int) -> void:
	var w := x2 - x1 + 1
	var h := y2 - y1 - 1
	if w > 0:
		b.xor_fill(x1, y1, w, 1, CURSOR_XOR)
		b.xor_fill(x1, y2, w, 1, CURSOR_XOR)
	if h > 0:
		b.xor_fill(x1, y1 + 1, 1, h, CURSOR_XOR)
		b.xor_fill(x2, y1 + 1, 1, h, CURSOR_XOR)


## timer_get_counter_unk(ticks): waits that many ticks.
## timer_get_counter_unk(10) between the path's pieces: until the timer is 10 ticks (0.1 s) on from
## now. Frames end it: one that ends within a millisecond of the 10 ticks counts (6 frames of 1/60 s
## are 0.1 s; the frame clock's whole microseconds make them 4 short).
func _walk_wait() -> void:
	var due := screen.clock_usec() + WALK_STEP_USEC - 1000
	while screen.clock_usec() < due:
		await screen.frame()


## track_setup on the buffers (through BtoVm); its result and what the editor reads of it.
func _track_setup() -> int:
	for i in MAP_BYTES:
		_vm.set_far_byte("td14_elem_map_main", i, _td14[i])
		_vm.set_far_byte("td15_terr_map_main", i, _td15[i])
	var r := _vm.track_setup() & 0xFF
	_pieces = _vm.get_var("track_pieces_counter")
	_path_cols.resize(MAP_BYTES)
	_path_rows.resize(MAP_BYTES)
	for i in MAP_BYTES:
		_path_cols[i] = _vm.far_byte("td21_col_from_path", i)
		_path_rows[i] = _vm.far_byte("td22_row_from_path", i)
	_start_col = _vm.get_byte("byte_45D90")
	_start_row = _vm.get_byte("byte_45E16")
	return r - 0x100 if r >= 0x80 else r


func _error_text(code: int) -> String:
	if code < 0 or code * 3 + 3 > ERROR_IDS.length():
		return ""
	return Menus.text(_tedit, ERROR_IDS.substr(code * 3, 3))


## trackrows / terrainrows: a row's offset in td14 (rows run upward in the file) and td15.
static func _trk(row: int) -> int:
	return 30 * (29 - row) if row >= 0 and row < 30 else 0


static func _ter(row: int) -> int:
	return 30 * row if row >= 0 and row < 30 else 0


func _item(i: int) -> int:
	return _td14[i] if i >= 0 and i < MAP_BYTES else 0


## td14[i] = v; a plugin piece's code puts its stand-in there and the piece in _placed, any other
## value takes a piece placed there off.
func _set_item(i: int, v: int) -> void:
	if i >= 0 and i < MAP_BYTES:
		if v < 0:
			_td14[i] = int(_codes[-1 - v]["stand_in"])
			_placed[i] = v
			return
		_td14[i] = v
		if not _placed.is_empty():
			_placed.erase(i)


## _item, with a plugin piece's code where one is placed.
func _shown(i: int) -> int:
	if not _placed.is_empty() and _placed.has(i):
		return _placed[i]
	return _item(i)


func _terr(i: int) -> int:
	return _td15[i] if i >= 0 and i < MAP_BYTES else 0


func _set_terr(i: int, v: int) -> void:
	if i >= 0 and i < MAP_BYTES:
		_td15[i] = v


## pboxshape[category * 0x24 + row * 6 + col]; past category 10 the plugin pages.
func _box_at(cat: int, row: int, col: int) -> int:
	if cat > 10:
		var page := _pages[cat - 11] if cat - 11 < _pages.size() else PackedInt32Array()
		var at := row * 6 + col
		return page[at] if row >= 0 and col >= 0 and at < page.size() else 0
	var i := cat * BOX_STRIDE + row * 6 + col
	return _pbox[i] if i >= 0 and i < _pbox.size() else 0


func _box(row: int, col: int) -> int:
	return _box_at(_cat, row, col)


## trkObjectList.ss_multiTileFlag: 1 two tiles down, 2 two across, 3 both (a plugin piece's stand-in's).
func _multi(e: int) -> int:
	if e < 0:
		return int(_codes[-1 - e]["span"])
	return TrackObjects.TABLE[e][4] if e < TrackObjects.TABLE.size() else 0


func _terrain_icon(t: int) -> StuntsSprite:
	if t < 0:
		t = int(_codes[-1 - t]["stand_in"])  # a plugin piece's code (the C check's walk): its stand-in's
	return _terrain_icons[t] if t < _terrain_icons.size() else _terrain_icons[0]


func _mask_of(e: int) -> StuntsSprite:
	if e < 0:
		return _piece_mask[-1 - e]
	return _mask[e] if e < _mask.size() else _mask[0]


func _fill_of(e: int) -> StuntsSprite:
	if e < 0:
		return _piece_fill[-1 - e]
	return _fill[e] if e < _fill.size() else _fill[0]


## The categories on the bar: the ten, then the plugin pages.
func _cat_total() -> int:
	return 10 + _pages.size()


## The plugin pieces of the plugins running (TrackRegistry.editor_pieces), by category, packed onto
## 6 x 6 pages (row by row, a two-tile piece's other halves 0xFF and 0xFE as in pbox), with their icons.
func _load_plugin_pieces() -> void:
	var host: PluginHost = menus.game.plugins if menus.game != null else null
	if host == null:
		return
	var by_cat := {}
	for spec in host.track.editor_pieces():
		var cat := int(spec["category"])
		if cat < 1 or cat > 10:
			cat = _category_of(int(spec["stand_in"]))
		if not by_cat.has(cat):
			by_cat[cat] = []
		by_cat[cat].append(spec)
	for cat in range(1, 11):
		var page := PackedInt32Array()
		for spec: Dictionary in by_cat.get(cat, []):
			_codes.append(spec)
			var code := -_codes.size()
			_add_icon(spec)
			var w := 2 if int(spec["span"]) & 2 else 1
			var h := 2 if int(spec["span"]) & 1 else 1
			var at := _free_cell(page, w, h)
			if at < 0:
				_pages.append(page)
				page = PackedInt32Array()
				at = _free_cell(page, w, h)
			if page.is_empty():
				page.resize(36)
			page[at] = code
			if w == 2:
				page[at + 1] = 0xFF
			if h == 2:
				page[at + 6] = 0xFE
				if w == 2:
					page[at + 7] = 0xFE
		if not page.is_empty():
			_pages.append(page)


## The first cell of `page` (row by row) with room for a w x h piece, -1 when it is full.
static func _free_cell(page: PackedInt32Array, w: int, h: int) -> int:
	for row in 7 - h:
		for col in 7 - w:
			var free := true
			for dr in h:
				for dc in w:
					var at := (row + dr) * 6 + col + dc
					free = free and (page.is_empty() or page[at] == 0)
			if free:
				return row * 6 + col
	return -1


## The category 1-10 whose pbox holds element `e`; 1 when none does.
func _category_of(e: int) -> int:
	for cat in range(1, 11):
		for i in BOX_STRIDE:
			if _box_at(cat, i / 6, i % 6) == e:
				return cat
	return 1


## A plugin piece's mask and filling: its icon (a StuntsSprite, or an Image in the game's palette)
## with its transparent pixels showing what is under it, else its stand-in's.
func _add_icon(spec: Dictionary) -> void:
	var icon: Variant = spec.get("icon")
	if icon is Image and menus.game != null:
		icon = StuntsSprite.from_image(icon as Image, menus.game.palette())
	if not (icon is StuntsSprite):
		_piece_mask.append(_mask_of(int(spec["stand_in"])))
		_piece_fill.append(_fill_of(int(spec["stand_in"])))
		return
	var s := icon as StuntsSprite
	var mask := _blank(s.width, s.height)
	var fill := _blank(s.width, s.height)
	for i in s.pixels.size():
		var v := s.pixels[i]
		mask.pixels[i] = 0xFF if v == StuntsSprite.TRANSPARENT else 0
		fill.pixels[i] = 0 if v == StuntsSprite.TRANSPARENT else v
	_piece_mask.append(mask)
	_piece_fill.append(fill)


## `track`'s plugin pieces onto the map (_placed): those the editor has whose anchor holds their stand-in.
func _take_pieces(track: Track) -> void:
	_placed.clear()
	for p in track.pieces:
		var i := int(p["row"]) * 30 + int(p["col"])
		for k in _codes.size():
			var spec := _codes[k]
			if spec["plugin"] == p["plugin"] and spec["name"] == p["piece"] and _item(i) == int(spec["stand_in"]):
				_placed[i] = -1 - k
				break


## `track` with the map's plugin pieces, their plugins' versions and those plugins' race options'
## values, the settings' now (PluginHost.option_values_of): its .TRX's.
func _with_pieces(track: Track) -> Track:
	var host: PluginHost = menus.game.plugins if menus.game != null else null
	var keys := _placed.keys()
	keys.sort()
	for i: int in keys:
		var spec := _codes[-1 - int(_placed[i])]
		track.pieces.append({"plugin": spec["plugin"], "piece": spec["name"], "col": i % 30, "row": i / 30})
		var info := host.info_of(str(spec["plugin"])) if host != null else null
		track.plugins[spec["plugin"]] = info.version if info != null else ""
	if host != null:
		track.options = host.option_values_of(track.plugins)
	return track


## A window as the shape sprite_make_wnd keeps its pixels in.
static func _shape_of(b: Bitmap8) -> StuntsSprite:
	var s := StuntsSprite.new()
	s.width = b.width
	s.height = b.height
	s.pixels = b.pixels
	return s


## cwd, xor, sub, sar, xor, sub: a division toward zero.
static func _trunc_div(v: int, d: int) -> int:
	return -((-v) / d) if v < 0 else v / d
