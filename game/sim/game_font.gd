class_name GameFont
extends RefCounted
## A .FNT file (FONTDEF, FONTN, FONTLED), loaded as raw bytes by file_load_resource
## and drawn by font_draw_text / font_op2 / font_set_unk (asmorig/seg012.asm).
##
## Header (words): 0 foreground colour, 2 background colour (unused by the draw),
## 8 x, 0xA y, 0xC bytes per glyph row, 0xE glyph height, 0x10 character width,
## 0x14 non-zero = proportional (a glyph then starts with its width byte).
## At 0x16: 256 word offsets of the glyphs in the file (0 = no glyph). A glyph row
## is bytes-per-row bytes of bits, most significant first.

var bytes := PackedByteArray()


## A font file; one of the game folder through GameFiles (a plugin's stands in for it).
static func load_file(path: String) -> GameFont:
	var font := GameFont.new()
	if GameFiles.covers(path):
		if not GameFiles.exists(path):
			return null
		font.bytes = GameFiles.read(path)
		return font if font.bytes.size() >= 0x216 else null
	var file := FileAccess.open(path, FileAccess.READ)
	if file == null:
		return null
	font.bytes = file.get_buffer(file.get_length())
	return font if font.bytes.size() >= 0x216 else null


func _word(offset: int) -> int:
	return bytes[offset] | (bytes[offset + 1] << 8)


## The colour the file keeps for its text (word 0; font_set_unk changes it in memory).
func colour() -> int:
	return _word(0)


## fontdef_unk_0E: the glyph height.
func height() -> int:
	return _word(0x0E)


## font_op2: the width of the whole text.
func text_width(text: String) -> int:
	var total := 0
	var proportional := bytes[0x14] != 0
	for c in text.to_ascii_buffer():
		var glyph := _word(0x16 + c * 2)
		if glyph == 0:
			continue
		total += bytes[glyph] if proportional else _word(0x10) & 0xFFFF
	return total


## font_draw_text: draws `text` with its top left at (x, y) into `image` (LA8, L = palette
## index, A = 255), set bits only, no clipping in the original (here: outside the image is dropped).
func draw_text(image: Image, text: String, x: int, y: int, color: int) -> void:
	var proportional := bytes[0x14] != 0
	var row_bytes := bytes[0x0C]
	var rows := _word(0x0E)
	var pen := x
	for c in text.to_ascii_buffer():
		var glyph := _word(0x16 + c * 2)
		if glyph == 0:
			continue
		var width := _word(0x10)
		var src := glyph
		if proportional:
			width = bytes[src]
			src += 1
			row_bytes = (width + 7) >> 3
		for row in rows:
			for b in row_bytes:
				var bits := bytes[src + row * row_bytes + b]
				for bit in 8:
					if bits & (0x80 >> bit):
						var px := pen + b * 8 + bit
						var py := y + row
						if px >= 0 and px < image.get_width() and py >= 0 and py < image.get_height():
							image.set_pixel(px, py, Dashboard._index_color(color))
		pen += width


## font_draw_text into a Bitmap8 (bg -1), or sub_345BC (bg >= 0): every bit of each glyph row's
## bytes drawn, set ones in fg and unset ones in bg, so the background covers whole bytes (the next
## glyph draws over what passes its width). Outside the picture is dropped (the original never clips).
func draw_indexed(bitmap: Bitmap8, text: String, x: int, y: int, fg: int, bg: int) -> void:
	var proportional := bytes[0x14] != 0
	var row_bytes := bytes[0x0C]
	var rows := _word(0x0E)
	var pen := x
	var has_layer := not bitmap.layer.is_empty()
	for c in text.to_ascii_buffer():
		var glyph := _word(0x16 + c * 2)
		if glyph == 0:
			continue
		var width := _word(0x10)
		var src := glyph
		if proportional:
			width = bytes[src]
			src += 1
			row_bytes = (width + 7) >> 3
		for row in rows:
			var py := y + row
			for b in row_bytes:
				var bits := bytes[src + row * row_bytes + b]
				for bit in 8:
					var px := pen + b * 8 + bit
					if px < 0 or px >= bitmap.width or py < 0 or py >= bitmap.height:
						continue
					if bits & (0x80 >> bit):
						bitmap.pixels[py * bitmap.width + px] = fg
					elif bg >= 0:
						bitmap.pixels[py * bitmap.width + px] = bg
					else:
						continue
					if has_layer:
						bitmap.layer[py * bitmap.width + px] = 0
		pen += width


## format_frame_as_string (asmorig/seg008.asm): minutes (width 2, space padded), ':', seconds
## (width 2, zero padded), at 60 * framespersec frames a minute; with `fraction` '.' and the
## hundredths (100 / framespersec times the frames left, width 2, zero padded).
static func format_time(frames: int, framespersec: int, fraction := false) -> String:
	var per_minute := 60 * framespersec
	var minutes := frames / per_minute
	frames -= minutes * per_minute
	var seconds := frames / framespersec
	frames -= seconds * framespersec
	var text := _pad(minutes, false) + ":" + _pad(seconds, true)
	if fraction:
		text += "." + _pad((100 / framespersec) * frames, true)
	return text


## print_int_as_string_maybe(value, zeros, width): itoa, then cut from the left or padded to `width`
## with spaces, or zeros if asked.
static func pad_int(value: int, width: int, zeros: bool) -> String:
	var s := str(value)
	if s.length() > width:
		s = s.substr(s.length() - width)
	while s.length() < width:
		s = ("0" if zeros else " ") + s
	return s


## print_int_as_string_maybe: itoa, then cut from the left or pad with spaces to width 2, zeros if asked.
static func _pad(value: int, zeros: bool) -> String:
	var s := str(value)
	if s.length() > 2:
		s = s.substr(s.length() - 2)
	while s.length() < 2:
		s = ("0" if zeros else " ") + s
	return s
