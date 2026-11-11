class_name StuntsSprite
extends RefCounted
## A 2D shape (SHAPE2D in the original): 16 header bytes, then width * height
## palette indices row by row. Index 0xFF is transparent (the blit in
## shape_op_explosion skips it).

const TRANSPARENT := 0xFF

var width := 0
var height := 0
## s2d_unk1 / s2d_unk2: where the sprite's anchor lies in the picture; the blit puts it at the given point.
var anchor_x := 0
var anchor_y := 0
## s2d_pos_x / s2d_pos_y: where the shape sits on the screen (or in its window).
var pos_x := 0
var pos_y := 0
var pixels := PackedByteArray()


static func parse(data: PackedByteArray) -> StuntsSprite:
	var s := StuntsSprite.new()
	s.width = data.decode_u16(0)
	s.height = data.decode_u16(2)
	s.anchor_x = data.decode_s16(4)
	s.anchor_y = data.decode_s16(6)
	s.pos_x = data.decode_u16(8)
	s.pos_y = data.decode_u16(10)
	s.pixels = data.slice(16, 16 + s.width * s.height)
	s.pixels = _unflip(s.pixels, s.width, s.height, data[14], data[15])
	return s


## file_unflip_shape2d (seg012.asm, c/shape2d.c): a shape whose s2d_unk6 has no
## high nibble and whose s2d_unk5 high nibble is 1 is stored column by column
## (2: two interlaced halves) and is turned into rows when the file is loaded.
static func _unflip(src: PackedByteArray, width: int, height: int, unk5: int, unk6: int) -> PackedByteArray:
	if (unk6 & 0xF0) != 0:
		return src
	var flag := unk5 >> 4
	if flag == 0 or flag >= 4:
		return src
	assert(flag != 3, "unhandled flip type 2 (loc_32BDE)")
	var out := src.duplicate()
	if flag == 1:
		for j in height:
			for i in width:
				out[i + j * width] = src[j + i * height]
	elif flag == 2:
		for j in range(0, height, 2):
			for i in width:
				out[i + j * width] = src[(j >> 1) + i * height]
		for j in range(0, height, 2):
			for i in width:
				out[width + i + j * width] = src[((height + j + 1) >> 1) + i * height]
	return out


## shape_op_explosion (asmorig/seg012.asm): the sprite scaled by `scale` / 256
## (at least 2), its anchor at (x, y), nearest-neighbour with the original's 8.8
## fixed-point stepping, clipped to `clip` (left, top, right and bottom
## exclusive, in the original's 320x200 pixels). Returns {x, y, image} for the
## part that is drawn (image is RGBA, transparent where the sprite is), or an
## empty dictionary when nothing is drawn.
func blit(scale: int, x: int, y: int, clip: Rect2i, palette: PackedColorArray) -> Dictionary:
	if scale < 2:
		return {}
	x -= (anchor_x * scale) >> 8
	y -= (anchor_y * scale) >> 8
	var h := (height * scale) >> 8
	var w := (width * scale) >> 8
	if h == 0 or w == 0:
		return {}
	var step := 0x10000 / scale
	var start := (step >> 8) >> 1  # centres the first sample
	var src := start + start * width
	var frac_x := 0
	var frac_y := 0
	var left := clip.position.x
	var top := clip.position.y
	var right := clip.end.x
	var bottom := clip.end.y
	if x < left:
		var visible := x + w - left
		if visible <= 0:
			return {}
		var product := (w - visible) * step
		frac_x = product & 0xFF
		src += (product >> 8) & 0xFFFF
		x = left
		w = visible
	if x + w - right >= 0:
		w -= x + w - right
		if w <= 0:
			return {}
	if y < top:
		var visible := y + h - top
		if visible <= 0:
			return {}
		var product := (h - visible) * step
		frac_y = product & 0xFF
		src += ((product >> 8) & 0xFFFF) * width
		y = top
		h = visible
	if y + h - bottom >= 0:
		h -= y + h - bottom
		if h <= 0:
			return {}
	var img := Image.create(w, h, false, Image.FORMAT_RGBA8)
	var row_start := src
	var acc_y := frac_y
	for row in h:
		var si := row_start
		var acc_x := frac_x
		for col in w:
			var index := pixels[si] if si < pixels.size() else TRANSPARENT
			if index != TRANSPARENT:
				img.set_pixel(col, row, palette[index])
			acc_x += step
			si += acc_x >> 8
			acc_x &= 0xFF
		acc_y += step
		row_start += (acc_y >> 8) * width
		acc_y &= 0xFF
	return {"x": x, "y": y, "image": img}
