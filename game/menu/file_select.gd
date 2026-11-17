class_name FileSelect
extends RefCounted
## do_fileselect_dialog (asmorig/seg008.asm): MAIN.RES "loa" as a kind 3 dialog ("Load @" with the
## title in its field, "Path:" with the folder in the next, then a line and eight rows). The files of
## the folder with the extension (up to 128, sorted as strcmp sorts) fill seven rows from `top`, the
## picked one dark on light; with more than seven, "(Scroll Up)" and "(Scroll Down)" stand in the rows
## above and below. Up and Down move the pick, a letter picks the first name starting with it, the
## mouse picks the row it is over and scrolls with a button held on the scroll rows; Enter or Space
## takes the name, Esc gives up. Up from the first name, a click on the path, or a folder with no such
## files edits the path (read_line); after that the folder is read again.
## The folder: "" is the game folder; a path is taken from the game folder unless it starts with "/".
## Its keys are the menus' (InputRouter.MENU_GROUPS), also over the track editor or the replay panel.

const MAX_FILES := 0x80
const ROWS := 7
## The rows' width: rects x1 to x1 + 0xA2.
const ROW_WIDTH := 0xA2
const PATH_LEN := 0x12
const NAME_LEN := 8


## Returns {"ok": bool, "path": the path as edited, "name": the name picked, without its extension}.
static func run(screen: MenuScreen, main_res: ResFile, path: String, ext: String, title: String) -> Dictionary:
	var groups := screen.input.menu_groups
	screen.input.menu_groups = PackedStringArray(InputRouter.MENU_GROUPS)
	var result := await _run(screen, main_res, path, ext, title)
	screen.input.menu_groups = groups
	return result


static func _run(screen: MenuScreen, main_res: ResFile, path: String, ext: String, title: String) -> Dictionary:
	var result := {"ok": false, "path": path, "name": ""}
	var fields := []
	fields.resize(20)
	fields.fill(0)
	var count := await Dialog.show(screen, 3, true, Menus.text(main_res, "loa"), -1, -1, Dialog.BORDER_COLOUR, fields)
	if count < 0:
		return result
	var video := screen.video
	var font := screen.font
	var fg := Dialog.DIALOG_FNT_COLOUR
	var bg := Dialog.BACK_COLOUR
	# the line through the scroll-up row
	var ly: int = fields[5] + 4
	video.fill(fields[4] - 4, ly, (fields[4] + 0xAB) - (fields[4] - 4) + 1, 1, Dialog.BORDER_COLOUR)
	var buf := title  # resID_byte1
	video.text(font, buf, fields[0], fields[1], fg, bg)
	var di: int = fields[2]
	var x1: Array[int] = []
	var x2: Array[int] = []
	var y1: Array[int] = []
	var y2: Array[int] = []
	for i in 10:
		x1.append(di)
		x2.append(di + ROW_WIDTH)
		y1.append(fields[i * 2 + 3] if i < 9 else y1[8] + 10)
		y2.append(y1[i] + 10)
	video.text(font, path, di, fields[3], fg, bg)
	while true:
		# loc_28036: the folder read
		var names := _find(screen.data_dir, path, ext)
		if names.is_empty():
			var edited := await ReadLine.run(screen, path, PATH_LEN, di, fields[3], fg, bg)
			path = edited[1]
			result["path"] = path
			if edited[0] == MenuScreen.KEY_ESC_CODE:
				break
			continue
		if names.size() > ROWS:
			buf = Menus.text(main_res, "lsu")
			video.text(font, buf, _centre(font, buf), y1[1], fg, bg)
			buf = Menus.text(main_res, "lsd")
			video.text(font, buf, _centre(font, buf), y1[9] - 1, fg, bg)
		var sel := 0  # var_716
		var top := 0  # var_69A
		var drawn_sel := 0xFF
		var drawn_top := 0xFF
		var done := 0  # var_2: 1 taken, -1 given up
		var edit := false
		screen.timer_get_delta()
		while true:
			if sel != drawn_sel or top != drawn_top:
				drawn_sel = sel
				drawn_top = top
				for si in ROWS:
					var row_fg := bg if top + si == sel else fg
					var row_bg := fg if top + si == sel else bg
					var shown := "        "
					if top + si < names.size():
						buf = names[top + si]
						shown = buf
					video.text(font, shown, di, y1[si + 2], row_fg, row_bg)
					# the rest of the row cleared from the width of resID_byte1 (the last name copied)
					var w := font.text_width(buf)
					video.fill(w + di, y1[si + 2], (di + ROW_WIDTH) - w - di, 8, bg)
			await screen.frame()
			var key := screen.input_checking(screen.timer_get_delta())
			var hit := screen.hit_test(10, x1, x2, y1, y2)
			var held := (screen.mouse_buttons & 3) != 0
			if hit == 0:
				if held:
					sel = 0
					top = -1
					key = 0
			elif hit == 1:
				if held:
					if top + sel != 0:
						sel -= 1
					if sel < top:
						top = sel
					key = 0
			elif hit == 9:
				if held:
					if sel != names.size() - 1:
						sel += 1
					key = 0
			elif hit != -1:
				if top + hit - 2 < names.size():
					sel = top + hit - 2
			match key:
				MenuScreen.KEY_ENTER_CODE, MenuScreen.KEY_SPACE_CODE:
					done = 1
				MenuScreen.KEY_ESC_CODE:
					done = -1
				MenuScreen.KEY_UP_CODE:
					sel -= 1
				MenuScreen.KEY_DOWN_CODE:
					if sel != names.size() - 1:
						sel += 1
				_:
					var k := _letter(key)
					if k != 0:
						for i in names.size():
							if _letter(names[i].unicode_at(0)) == k:
								sel = i
								break
			if sel < top:
				top = sel
			if top < 0:
				edit = true
				break
			while top + 6 < sel:
				top += 1
			if done == -1:
				break
			if done == 1:
				result["ok"] = true
				result["name"] = names[sel]
				break
		if not edit:
			break
		var edited := await ReadLine.run(screen, path, PATH_LEN, di, fields[3], fg, bg)
		path = edited[1]
		result["path"] = path
		if edited[0] == MenuScreen.KEY_ESC_CODE:
			break
	Dialog.restore_saved(screen)
	return result


## do_savefile_dialog (asmorig/seg008.asm): MAIN.RES "sav" as a kind 3 dialog ("Save @" with the
## title, "Path:" and "Name:" with the folder and the name in their fields). The name is edited first
## (read_line, 8 characters; its spaces become "_"), Enter takes it, Esc gives up, any other key that
## ends the line (Up, Down, Tab) edits the path (18 characters; Esc gives up), then the name again.
## Returns {"ok": Enter, "path", "name"}: the buffers as edited, given up or not.
static func save(screen: MenuScreen, main_res: ResFile, path: String, name: String, title: String) -> Dictionary:
	var groups := screen.input.menu_groups
	screen.input.menu_groups = PackedStringArray(InputRouter.MENU_GROUPS)
	var result := await _save(screen, main_res, path, name, title)
	screen.input.menu_groups = groups
	return result


static func _save(screen: MenuScreen, main_res: ResFile, path: String, name: String, title: String) -> Dictionary:
	var result := {"ok": false, "path": path, "name": name}
	var fields := []
	fields.resize(6)
	fields.fill(0)
	var count := await Dialog.show(screen, 3, true, Menus.text(main_res, "sav"), -1, -1, Dialog.BORDER_COLOUR, fields)
	if count < 0:
		return result
	var video := screen.video
	var font := screen.font
	var fg := Dialog.DIALOG_FNT_COLOUR
	var bg := Dialog.BACK_COLOUR
	video.text(font, title, fields[0], fields[1], fg, bg)
	video.text(font, path, fields[2], fields[3], fg, bg)
	video.text(font, name, fields[4], fields[5], fg, bg)
	while true:
		var edited := await ReadLine.run(screen, name, NAME_LEN, fields[4], fields[5], fg, bg)
		name = (edited[1] as String).replace(" ", "_")
		result["name"] = name
		var key: int = edited[0]
		if key == MenuScreen.KEY_ESC_CODE:
			break
		if key == MenuScreen.KEY_ENTER_CODE:
			result["ok"] = true
			break
		edited = await ReadLine.run(screen, path, PATH_LEN, fields[2], fields[3], fg, bg)
		path = edited[1]
		result["path"] = path
		if edited[0] == MenuScreen.KEY_ESC_CODE:
			break
	Dialog.restore_saved(screen)
	return result


## font_op2_alt: the column that centres the text on the screen.
static func _centre(font: GameFont, s: String) -> int:
	return Dialog._trunc_half(320 - font.text_width(s))


## g_ascii_props: a letter as lower case, else 0 (keys past ASCII are no letters).
static func _letter(c: int) -> int:
	if c >= 0x41 and c <= 0x5A:
		return c + 0x20
	if c >= 0x61 and c <= 0x7A:
		return c
	return 0


## The folder that `path` names: "" the game folder, else from the game folder unless absolute.
static func folder(data_dir: String, path: String) -> String:
	var p := path.replace("\\", "/")
	if p == "":
		return data_dir
	if p.begins_with("/"):
		return p
	return data_dir.path_join(p)


## file_combine_and_find(path, "*", ext) and file_find_next_alt: the names of the folder's files with
## the extension (any case, as DOS matches), without it (parse_filepath_separators), the first 128.
## DOS gives the names in upper case (Test.TRK is TEST), so they are shown and sorted that way.
static func _find(data_dir: String, path: String, ext: String) -> PackedStringArray:
	var out := PackedStringArray()
	var dir := DirAccess.open(folder(data_dir, path))
	if dir == null:
		return out
	for f in dir.get_files():
		if f.to_lower().ends_with(ext.to_lower()):
			out.append(f.substr(0, f.length() - ext.length()).to_upper())
			if out.size() == MAX_FILES:
				break
	if out.size() > 1:
		# the exchange sort with strcmp: byte order
		var sorted := Array(out)
		sorted.sort_custom(func(a: String, b: String) -> bool: return _strcmp(a, b) < 0)
		out = PackedStringArray(sorted)
	return out


static func _strcmp(a: String, b: String) -> int:
	var x := a.to_ascii_buffer()
	var y := b.to_ascii_buffer()
	for i in mini(x.size(), y.size()):
		if x[i] != y[i]:
			return x[i] - y[i]
	return x.size() - y.size()


## The file `name` + `ext` in the folder `path`, matched in any case (DOS names have no case), or "".
static func file_path(data_dir: String, path: String, name: String, ext: String) -> String:
	var dir_path := folder(data_dir, path)
	var want := (name + ext).to_lower()
	var dir := DirAccess.open(dir_path)
	if dir == null:
		return ""
	for f in dir.get_files():
		if f.to_lower() == want:
			return dir_path.path_join(f)
	return ""
