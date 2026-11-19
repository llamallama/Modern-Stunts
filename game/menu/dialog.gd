class_name Dialog
extends RefCounted
## show_dialog (asmorig/seg008.asm): a text resource drawn in a black box with a frame, straight onto
## the screen. In the text "]" ends a line, "}" adds a 4-pixel gap (3 among the buttons), "@" marks a
## field and "[" starts a button, which runs to the next "[" or the end.
##
## Kinds: 0 draws and returns 0 (show_waiting); 1 waits for a key, 0 for Esc, else 1; 2 lets the
## player pick a button (arrows, mouse, Enter/Space, a two-button dialog also by the buttons' first
## letters) and returns its index, -1 for Esc; 3 returns the number of fields and writes their
## positions into `extra`; 4 shows the box for 8 counts of the 20 Hz counter (40 ticks, sub_2EB1E)
## and returns 1. With `save` the screen under the box comes back afterwards.
## For kind 2 a non-zero `extra[i]` greys button i out (performGraphColor) and skips it.
## Kinds 1 and 2 take the menus' keys (InputRouter.MENU_GROUPS), also over the track editor or the
## replay panel.

const DIALOG_FNT_COLOUR := 15  # dialog_fnt_colour
const BACK_COLOUR := 0  # word_3EB90
const GREY_COLOUR := 1  # performGraphColor
const BORDER_COLOUR := 4  # dialogarg2

## The screen under the last box drawn with `save` (sub_274B0's buffer), for restore_saved.
static var _saved := []


static func show(screen: MenuScreen, kind: int, save: bool, text: String, x: int, y: int, border: int, extra: Array = [], initial: int = 0) -> int:
	var font := screen.font
	var video := screen.video
	var chars := text.to_ascii_buffer()
	var line_h := font.height() + 2  # var_1D6
	# the box's size: the widest line (at least 32) and the lines' heights
	var w := 32
	var h := 0
	var buf := ""
	for c in chars:
		if c == 0x5D or c == 0x7D:  # ] }
			w = maxi(w, font.text_width(buf))
			buf = ""
			h += line_h if c == 0x5D else 4
		else:
			buf += char(c)
	w = (w + 24) & ~7
	if x == -1:
		x = _trunc_half(320 - w) & ~7
	if y == -1:
		y = _trunc_half(200 - h)
	var left := x
	var right := x + w
	var top := y - 8
	var bottom := y + h + 8
	x += 8
	w -= 16
	var saved := []
	if save:
		saved = _save(video, left, right, top, bottom)
		_saved = saved
	video.set_clip(left, right, top, bottom)
	video.clear(0)
	video.frame(x - 4, y - 4, x + w + 4, y + h + 4, border)
	video.reset_clip()
	# the text up to the first button
	buf = ""
	var line := 1
	var fields := 0
	var i := 0
	while i < chars.size() and chars[i] != 0:
		var c := chars[i]
		if c == 0x5B:  # [
			break
		if c == 0x5D or c == 0x7D:
			video.text(font, buf, x, y + line, DIALOG_FNT_COLOUR, BACK_COLOUR)
			buf = ""
			line += line_h if c == 0x5D else 4
		elif c == 0x40:  # @
			if kind == 3:
				extra[fields] = font.text_width(buf) + x
				extra[fields + 1] = y + line
				fields += 2
			buf += " "
		else:
			buf += char(c)
		i += 1
	# the buttons: where each starts (after "["), its length and rectangle
	var starts: Array[int] = []
	var lengths: Array[int] = []
	var bx1: Array[int] = []
	var bx2: Array[int] = []
	var by1: Array[int] = []
	var by2: Array[int] = []
	while i < chars.size() and chars[i] == 0x5B:
		i += 1
		starts.append(i)
		bx1.append(font.text_width(buf) + x)
		by1.append(y + line)
		by2.append(y + line + line_h)
		var count := 0
		buf += " "
		var bw := 0
		while i < chars.size() and chars[i] != 0 and chars[i] != 0x5B:
			var c := chars[i]
			if c == 0x5D or c == 0x7D:
				bw = font.text_width(buf)
				buf = ""
				line += line_h if c == 0x5D else 3
			else:
				buf += char(c)
				count += 1
			i += 1
		lengths.append(count)
		if bw == 0:
			bw = font.text_width(buf)
		bx2.append(bx1[-1] + bw)
	var n := starts.size()
	if n > 2 and bx1[0] == bx1[1] and bx1[1] == bx1[2]:
		for j in n:
			bx2[j] = bx1[j] + w
	var result := 1
	# the menus' own keys, also over the track editor or the replay panel (InputRouter.MENU_GROUPS)
	var groups := screen.input.menu_groups
	if kind == 1 or kind == 2:
		screen.input.menu_groups = PackedStringArray(InputRouter.MENU_GROUPS)
	match kind:
		0:
			return 0
		1:
			var key := 0
			while key == 0:
				await screen.frame()
				key = screen.input_checking(screen.timer_get_delta())
			if key == MenuScreen.KEY_ESC_CODE:
				result = 0
			await screen.check_input()
		2:
			result = await _pick(screen, chars, starts, lengths, bx1, bx2, by1, by2, extra, initial)
		3:
			return fields / 2
		4:
			var waited := 0
			screen.timer_get_delta()
			while waited < 40:
				await screen.frame()
				waited += screen.timer_get_delta()
	screen.input.menu_groups = groups
	if save:
		_restore(video, saved)
	return result


## The box's text height as show_dialog sums it (a line per "]", 4 pixels per "}"); the box runs
## from y - 8 to y + this + 8.
static func box_height(font: GameFont, text: String) -> int:
	var h := 0
	for c in text.to_ascii_buffer():
		if c == 0x5D:
			h += font.height() + 2
		elif c == 0x7D:
			h += 4
	return h


## Kind 2's loop: the buttons redrawn whenever the pick changes (the picked one dark on light).
static func _pick(screen: MenuScreen, chars: PackedByteArray, starts: Array[int], lengths: Array[int], bx1: Array[int], bx2: Array[int], by1: Array[int], by2: Array[int], extra: Array, initial: int) -> int:
	var n := starts.size()
	var sel := initial
	var last := 0xFF
	screen.timer_get_delta()
	var hot := [-1, -1]
	if n == 2:
		for b in 2:
			var j := 0
			while j < lengths[b] and chars[starts[b] + j] == 0x20:
				j += 1
			hot[b] = _lower(chars[starts[b] + j])
	while true:
		if sel != last:
			for j in n:
				var fg := DIALOG_FNT_COLOUR
				var bg := BACK_COLOUR
				if _off(extra, j):
					fg = GREY_COLOUR
				elif j == sel:
					fg = BACK_COLOUR
					bg = DIALOG_FNT_COLOUR
				var label := chars.slice(starts[j], starts[j] + lengths[j]).get_string_from_ascii()
				screen.video.text(screen.font, label, bx1[j], by1[j], fg, bg)
			if last == 0xFF:
				await screen.check_input()
			last = sel
		await screen.frame()
		var key := screen.input_checking(screen.timer_get_delta())
		var hit := screen.hit_test(n, bx1, bx2, by1, by2)
		if hit != -1 and not _off(extra, hit):
			sel = hit
		if n == 2 and key != 0:
			var k := _lower(key)
			if k == hot[0]:
				sel = 0
				key = MenuScreen.KEY_ENTER_CODE
			elif k == hot[1]:
				sel = 1
				key = MenuScreen.KEY_ENTER_CODE
		match key:
			MenuScreen.KEY_SPACE_CODE, MenuScreen.KEY_ENTER_CODE:
				await screen.check_input()
				break
			MenuScreen.KEY_ESC_CODE:
				sel = 0xFF
				await screen.check_input()
				break
			MenuScreen.KEY_UP_CODE, MenuScreen.KEY_LEFT_CODE:
				var from := sel
				for _i in n:  # every button greyed: the selection stays
					sel = n - 1 if sel == 0 else sel - 1
					if not _off(extra, sel):
						break
				if _off(extra, sel):
					sel = from
			MenuScreen.KEY_RIGHT_CODE, MenuScreen.KEY_DOWN_CODE:
				var from := sel
				for _i in n:
					sel = 0 if sel + 1 >= n else sel + 1
					if not _off(extra, sel):
						break
				if _off(extra, sel):
					sel = from
	return -1 if sel == 0xFF else sel


## Button j greyed: a non-zero extra[j] (none past the end of extra).
static func _off(extra: Array, j: int) -> bool:
	return j >= 0 and j < extra.size() and extra[j] != 0


## g_ascii_props bit 0 (upper case) gives the lower-case letter.
static func _lower(c: int) -> int:
	return c + 0x20 if c >= 0x41 and c <= 0x5A else c


## cwd, sub ax, dx, sar ax, 1: half, rounded toward zero.
static func _trunc_half(v: int) -> int:
	return -((-v) >> 1) if v < 0 else v >> 1


## sub_275C6: the screen under the last box drawn with `save` put back (kind 3's caller does it).
static func restore_saved(screen: MenuScreen) -> void:
	if not _saved.is_empty():
		_restore(screen.video, _saved)


## sub_274B0 / sub_275C6: the screen under the box (and its 3D layer and sharper picture) kept and put back.
static func _save(video: Bitmap8, left: int, right: int, top: int, bottom: int) -> Array:
	var r := Rect2i(left, top, right - left, bottom - top).intersection(Rect2i(0, 0, video.width, video.height))
	var pixels := PackedByteArray()
	var layer := PackedByteArray()
	for py in range(r.position.y, r.end.y):
		for px in range(r.position.x, r.end.x):
			pixels.append(video.pixels[py * video.width + px])
			if not video.layer.is_empty():
				layer.append(video.layer[py * video.width + px])
	var hires: Image = null
	if video.hires != null and r.has_area():
		hires = video.hires.get_region(Rect2i(r.position * Bitmap8.HIRES, r.size * Bitmap8.HIRES))
	return [r, pixels, layer, hires]


static func _restore(video: Bitmap8, saved: Array) -> void:
	var r: Rect2i = saved[0]
	var pixels: PackedByteArray = saved[1]
	var layer: PackedByteArray = saved[2]
	if not layer.is_empty() and video.layer.is_empty():
		video.layer.resize(video.width * video.height)
	var k := 0
	for py in range(r.position.y, r.end.y):
		for px in range(r.position.x, r.end.x):
			video.pixels[py * video.width + px] = pixels[k]
			if not video.layer.is_empty():
				video.layer[py * video.width + px] = layer[k] if not layer.is_empty() else 0
			k += 1
	var hires: Image = saved[3]
	if hires != null:
		video.ensure_hires()
		video.hires.blit_rect(hires, Rect2i(Vector2i.ZERO, hires.get_size()), r.position * Bitmap8.HIRES)
		video.hires_rev = Bitmap8.next_rev()
