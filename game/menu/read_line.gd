class_name ReadLine
extends RefCounted
## call_read_line (seg008.asm) with read_line (seg032.asm), flags 2: a text
## field without the time-out and idle callback. Controllers step letters.

# set_add_value(4) on the 20 Hz counter, which counts 5 hundredths a step
const BLINK_TICKS := 4 * 5
# A design choice: names first, then the rest of what read_line accepts
const LETTERS := " ABCDEFGHIJKLMNOPQRSTUVWXYZabcdefghijklmnopqrstuvwxyz0123456789!\"#$%&'()*+,-./:;<=>?@[\\]^_`"
# A design choice: dark grey for the faint letter
const FAINT_COLOUR := 8
# A design choice: the faint letter of an empty field
const EMPTY_FIELD_LETTER := "A"


## Returns [key, text]. Without `next_field`, a controller's Tab does nothing.
static func run(screen: MenuScreen, text: String, max_len: int, x: int, y: int, fg: int, bg: int, next_field := true) -> Array:
	screen.pointer_hidden = true
	var line := _Line.new(screen, text, max_len, x, y, fg, bg)
	line.next_field = next_field
	var was := screen.input.text_entry
	screen.input.text_entry = true  # every key gives its own code (InputRouter)
	var key := await line.loop()
	screen.input.text_entry = was
	screen.pointer_hidden = false
	# call_read_line: the spaces at the end cut off
	var end := line.strlen() - 1
	while end >= 0 and line.b[end] == 0x20:
		end -= 1
	return [key, line.b.slice(0, end + 1).get_string_from_ascii()]


class _Line:
	var screen: MenuScreen
	var b := PackedByteArray()
	var max_len := 0
	var max_width := 0  # word_42A20
	var x := 0  # word_42A18
	var y := 0  # word_42A1A
	var fg := 0
	var bg := 0
	var cursor := 0  # word_42A22
	var cursor_rows := 1  # word_42A16
	var shown := true  # word_42A1C
	var insert := false
	## The last key came from a device's action press, not the keyboard.
	var controller := false
	## Up or down changed the letter at the cursor since the cursor moved there.
	var stepped := false
	## The dialog has another field for Tab to move to.
	var next_field := true

	func _init(s: MenuScreen, text: String, length: int, px: int, py: int, f: int, k: int) -> void:
		screen = s
		max_len = length
		max_width = length * 9 + 9
		x = px
		y = py
		fg = f
		bg = k
		b.resize(length + 2)
		var src := text.to_ascii_buffer()
		for i in mini(src.size(), length):
			b[i] = src[i]
		b[length] = 0
		cursor = 0  # flags & 2
		for i in range(strlen(), length):
			b[i] = 0x20

	func strlen() -> int:
		var n := 0
		while n < b.size() and b[n] != 0:
			n += 1
		return n

	func _text(count: int) -> String:
		return b.slice(0, count).get_string_from_ascii()

	## read_line_helper: the cursor drawn or taken off (xor) while it shows.
	func _cursor() -> void:
		if not shown:
			return
		cursor = mini(cursor, strlen())
		var font := screen.font
		var ghost := _ghost()
		var under := ghost if ghost != "" else char(b[cursor]) if b[cursor] != 0 else " "
		var w := font.text_width(under)
		var cx := font.text_width(_text(cursor)) + x
		var cy := font.height() + y - cursor_rows
		screen.video.xor_fill(cx, cy, w, cursor_rows, fg)

	## read_line_helper2: text cut to the field's width, drawn, the rest cleared.
	func _draw() -> void:
		var font := screen.font
		if max_width != 0:
			while strlen() > 0 and font.text_width(_text(strlen())) > max_width:
				b[strlen() - 1] = 0
		cursor = mini(cursor, strlen())
		var shown_text := _text(strlen())
		screen.video.text(font, shown_text, x, y, fg, bg)
		if max_width != 0:
			var w := font.text_width(shown_text)
			if max_width - w > 0:
				screen.video.fill(w + x, y, max_width - w, font.height(), bg)

	## _draw, then the faint letter if there is one.
	func _refresh() -> void:
		_draw()
		var ghost := _ghost()
		if ghost != "":
			var at := screen.font.text_width(_text(cursor)) + x
			screen.video.text(screen.font, ghost, at, y, FAINT_COLOUR)

	## With a controller, at an unstepped cursor past the text: the last letter,
	## else EMPTY_FIELD_LETTER. Up and down step from it, and right keeps it.
	func _ghost() -> String:
		if not controller or stepped or cursor >= max_len or cursor < _text_end():
			return ""
		return char(b[_text_end() - 1]) if _text_end() > 0 else EMPTY_FIELD_LETTER

	## One past the last letter that is not a space.
	func _text_end() -> int:
		var end := strlen()
		while end > 0 and b[end - 1] == 0x20:
			end -= 1
		return end

	## Switches to the key's mode. The cursor is a block with a controller or in
	## insert mode, else a line.
	func _set_controller(now: bool) -> void:
		if now == controller:
			return
		_cursor()
		controller = now
		stepped = false
		cursor_rows = 8 if insert or controller else 1
		_refresh()
		_cursor()

	## After a cursor move: the faint letter redrawn with a controller.
	func _moved() -> void:
		stepped = false
		if controller:
			_refresh()
		_cursor()

	## The letter at the cursor moved `step` places in LETTERS.
	func _step_letter(step: int) -> void:
		if cursor >= max_len:
			return
		_cursor()
		var ghost := _ghost()
		# a letter missing from LETTERS (only in the starting text) counts as a space
		var at := maxi(LETTERS.find(ghost if ghost != "" else char(b[cursor])), 0)
		_set_letter(LETTERS.unicode_at(posmod(at + step, LETTERS.length())))
		stepped = true
		_refresh()
		_cursor()

	func _set_letter(code: int) -> void:
		if b[cursor] == 0:
			b[cursor + 1] = 0
		b[cursor] = code

	## The letter before the cursor taken out, the rest moved left.
	func _backspace() -> void:
		if cursor != 0:
			_cursor()
			cursor -= 1
			for i in range(cursor, max_len):
				b[i] = b[i + 1]
			b[max_len - 1] = 0x20
			stepped = false
			_refresh()
			_cursor()

	func loop() -> int:
		controller = not screen.last_key_typed
		cursor_rows = 8 if controller else 1
		_refresh()
		shown = true
		_cursor()
		var first := true
		var blink := 0
		screen.timer_get_delta()
		while true:
			await screen.frame()
			var key := screen.read_key()
			if key == 0:
				blink += screen.timer_get_delta()
				if blink >= BLINK_TICKS:
					blink = 0
					var was := shown
					shown = true
					_cursor()
					shown = not was
				continue
			_set_controller(not screen.last_key_typed)
			match key:
				MenuScreen.KEY_UP_CODE when controller:
					_step_letter(1)
				MenuScreen.KEY_DOWN_CODE when controller:
					_step_letter(-1)
				0x09 when controller and not next_field:
					pass
				MenuScreen.KEY_ENTER_CODE, MenuScreen.KEY_ESC_CODE, MenuScreen.KEY_UP_CODE, MenuScreen.KEY_DOWN_CODE, 0x09:
					_cursor()
					if controller:
						_draw()  # the faint letter taken off
					return key
				MenuScreen.KEY_RIGHT_CODE:
					_cursor()
					var ghost := _ghost()
					if ghost != "":
						_set_letter(ghost.unicode_at(0))
					if max_len > cursor:
						cursor += 1
					_moved()
				MenuScreen.KEY_LEFT_CODE:
					_cursor()
					if cursor != 0:
						cursor -= 1
					_moved()
				MenuScreen.KEY_HOME_CODE:
					_cursor()
					cursor = 0
					_moved()
				MenuScreen.KEY_END_CODE:
					_cursor()
					cursor = strlen()
					_moved()
				MenuScreen.KEY_INSERT_CODE:
					_cursor()
					insert = not insert
					cursor_rows = 8 if insert or controller else 1
					_cursor()
				MenuScreen.KEY_DELETE_CODE:
					if max_len > cursor and b[cursor] != 0:
						_cursor()
						for i in range(cursor, max_len):
							b[i] = b[i + 1]
						b[max_len - 1] = 0x20
						_refresh()
						_cursor()
				0x08:
					_backspace()
				MenuScreen.KEY_SPACE_CODE when controller:
					_backspace()  # a controller's menu_select
				_:
					if key >= 0x20 and key <= 0x7A and max_len > cursor:
						_cursor()
						if first:
							cursor = 0
							for i in max_len:
								b[i] = 0x20
						if b[cursor] == 0:
							b[cursor + 1] = 0
						if insert:
							for i in range(max_len - 2, cursor - 1, -1):
								b[i + 1] = b[i]
						b[cursor] = key
						if max_len > cursor:
							cursor += 1
						stepped = false
						_refresh()
						_cursor()
			first = false
		return 0
