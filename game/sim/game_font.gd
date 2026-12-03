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
							image.set_pixel(px, py, Dashboard.index_color(color))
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
	var cells := []  # [pen, cell, mask] per glyph drawn
	var pen := x
	var right := x
	for c in text.to_ascii_buffer():
		var glyph := _word(0x16 + c * 2)
		if glyph == 0:
			continue
		var cell: Array = _cell(c, fg, bg)
		cells.append([pen] + cell)
		right = maxi(right, pen + (cell[0] as Image).get_width())
		pen += cell[2]
	var line_size := Vector2i(right - x, _word(0x0E))
	if line_size.x * line_size.y < Bitmap8.BLOCK_MIN_PIXELS:
		_draw_indexed_pixels(bitmap, text, x, y, fg, bg)
		return
	var line := Image.create(line_size.x, line_size.y, false, Image.FORMAT_R8)
	var line_mask := Image.create(line_size.x, line_size.y, false, Image.FORMAT_LA8)
	for drawn: Array in cells:
		var cell: Image = drawn[1]
		var mask: Image = drawn[2]
		var area := Rect2i(Vector2i.ZERO, cell.get_size())
		line.blit_rect_mask(cell, mask, area, Vector2i(drawn[0] - x, 0))
		line_mask.blit_rect_mask(mask, mask, area, Vector2i(drawn[0] - x, 0))
	bitmap.put_masked(line, line_mask, Vector2i(x, y))


var _cells := {}


## A glyph's whole bytes in `fg` (set bits) and `bg` (the rest), with the
## mask of what draw_indexed writes (all, or the set bits when bg < 0), and
## its width.
func _cell(c: int, fg: int, bg: int) -> Array:
	var key := Vector3i(c, fg, bg)
	if _cells.has(key):
		return _cells[key]
	var src := _word(0x16 + c * 2)
	var width := _word(0x10)
	var row_bytes := bytes[0x0C]
	if bytes[0x14] != 0:
		width = bytes[src]
		src += 1
		row_bytes = (width + 7) >> 3
	var rows := _word(0x0E)
	var pixels := PackedByteArray()
	pixels.resize(row_bytes * 8 * rows)
	var shown := PackedByteArray()
	shown.resize(pixels.size() * 2)
	for i in pixels.size():
		var on := bytes[src + i / (row_bytes * 8) * row_bytes + i % (row_bytes * 8) / 8] & (0x80 >> (i % 8))
		pixels[i] = fg if on else maxi(bg, 0)
		shown[i * 2 + 1] = 0xFF if on or bg >= 0 else 0
	var cell := [Image.create_from_data(row_bytes * 8, rows, false, Image.FORMAT_R8, pixels),
			Image.create_from_data(row_bytes * 8, rows, false, Image.FORMAT_LA8, shown), width]
	_cells[key] = cell
	return cell


func _draw_indexed_pixels(bitmap: Bitmap8, text: String, x: int, y: int, fg: int, bg: int) -> void:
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
	var text := pad_int(minutes, 2, false) + ":" + pad_int(seconds, 2, true)
	if fraction:
		text += "." + pad_int((100 / framespersec) * frames, 2, true)
	return text


## print_int_as_string_maybe: cut from the left or padded to `width`.
static func pad_int(value: int, width: int, zeros: bool) -> String:
	var s := str(value)
	if s.length() > width:
		s = s.substr(s.length() - width)
	while s.length() < width:
		s = ("0" if zeros else " ") + s
	return s
