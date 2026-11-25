class_name GameFont
extends RefCounted
## A .FNT file (format in docs/formats.md) drawn as font_draw_text, font_op2
## and font_set_unk (seg012) do.

## The most a glyph can cover on the 320x200 screen.
const MAX_ROWS := 200
const MAX_ROW_BYTES := 40

var bytes := PackedByteArray()


## The game folder's through GameFiles, where a plugin's file can stand in.
static func load_file(path: String) -> GameFont:
	var font := GameFont.new()
	if GameFiles.covers(path):
		if not GameFiles.exists(path):
			return null
		font.bytes = GameFiles.read(path)
		return font if font._valid() else null
	font.bytes = ResFile.read_capped(path, Pack.MAX_SIZE)
	if font.bytes.is_empty():
		return null
	return font if font._valid() else null


## Every glyph's rows lie inside the file and none is taller or wider than
## the screen.
func _valid() -> bool:
	if bytes.size() < 0x216:
		return false
	var rows := _word(0x0E)
	if rows > MAX_ROWS:
		return false
	for c in 256:
		var glyph := _word(0x16 + c * 2)
		if glyph == 0:
			continue
		if glyph >= bytes.size():
			return false
		var row_bytes := bytes[0x0C]
		var start := glyph
		if bytes[0x14] != 0:
			row_bytes = (bytes[glyph] + 7) >> 3
			start += 1
		if row_bytes > MAX_ROW_BYTES or start + rows * row_bytes > bytes.size():
			return false
	return true


func _word(offset: int) -> int:
	return bytes[offset] | (bytes[offset + 1] << 8)


## Word 0, which font_set_unk changes in memory.
func colour() -> int:
	return _word(0)


## fontdef_unk_0E.
func height() -> int:
	return _word(0x0E)


## font_op2.
func text_width(text: String) -> int:
	var total := 0
	var proportional := bytes[0x14] != 0
	for c in text.to_ascii_buffer():
		var glyph := _word(0x16 + c * 2)
		if glyph == 0:
			continue
		total += bytes[glyph] if proportional else _word(0x10) & 0xFFFF
	return total


## font_draw_text into an LA8 image, set bits only; it drops what is outside,
## where the original never clips.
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
			if y + row < 0 or y + row >= image.get_height():
				continue
			for b in row_bytes:
				if pen + b * 8 >= image.get_width() or pen + b * 8 + 8 <= 0:
					continue
				var bits := bytes[src + row * row_bytes + b]
				for bit in 8:
					if bits & (0x80 >> bit):
						var px := pen + b * 8 + bit
						var py := y + row
						if px >= 0 and px < image.get_width() and py >= 0 and py < image.get_height():
							image.set_pixel(px, py, Dashboard._index_color(color))
		pen += width


## `text` in palette colour `colour` over `shadow` one pixel right and down.
func shadowed_image(text: String, palette: PackedColorArray, colour: int, shadow: int) -> Image:
	var w := text_width(text) + 2
	var h := height() + 2
	var indices := Image.create(w, h, false, Image.FORMAT_LA8)
	draw_text(indices, text, 1, 1, shadow)
	draw_text(indices, text, 0, 0, colour)
	var out := Image.create(w, h, false, Image.FORMAT_RGBA8)
	for py in h:
		for px in w:
			var t := indices.get_pixel(px, py)
			var index := roundi(t.r * 255.0)
			if t.a > 0.5 and index < palette.size():
				out.set_pixel(px, py, palette[index])
	return out


## font_draw_text (bg -1) or sub_345BC: bg fills whole bytes, which the next
## glyph overdraws; drops what is outside, where the original never clips.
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
			if py < 0 or py >= bitmap.height:
				continue
			for b in row_bytes:
				if pen + b * 8 >= bitmap.width or pen + b * 8 + 8 <= 0:
					continue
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


## format_frame_as_string (seg008): minutes space padded, ":ss", and with
## `fraction` ".hh" from (100 / framespersec) * frames left.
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


## print_int_as_string_maybe: cut from the left or padded to `width`.
static func pad_int(value: int, width: int, zeros: bool) -> String:
	var s := str(value)
	if s.length() > width:
		s = s.substr(s.length() - width)
	while s.length() < width:
		s = ("0" if zeros else " ") + s
	return s


## print_int_as_string_maybe at width 2.
static func _pad(value: int, zeros: bool) -> String:
	var s := str(value)
	if s.length() > 2:
		s = s.substr(s.length() - 2)
	while s.length() < 2:
		s = ("0" if zeros else " ") + s
	return s
