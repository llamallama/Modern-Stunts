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
## The shape drawn sharper (ViewRegistry.set_picture: RGBA8, a whole number of times the width and
## height, alpha 0 where it is transparent), null for none (not in the original).
var hires: Image
var _hires_at := {}


## How many times the shape's size `hires` is (0 without one).
func hires_scale() -> int:
	return hires.get_width() / width if hires != null and width > 0 else 0


## `hires` at `scale` times the shape's size (resized to the nearest pixel, kept), null without one.
func hires_at(scale: int) -> Image:
	if hires == null or hires_scale() == scale:
		return hires
	if not _hires_at.has(scale):
		var image := hires.duplicate() as Image
		image.resize(width * scale, height * scale, Image.INTERPOLATE_NEAREST)
		_hires_at[scale] = image
	return _hires_at[scale]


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
	if ViewRegistry.current != null:
		s.hires = ViewRegistry.current.picture_for(data, s)
	return s


## A shape of an EGA file (.PES, c/shape2d.c) as file_load_shape2d makes it for the screen: up to four
## bit planes of width bytes by height rows (file_unflip_shape2d_pes: with s2d_unk6's high nibble
## clear, the planes whose bit is set in s2d_unk5's high nibble are stored column by column), each
## pixel starting at s2d_unk4's high nibble and or-ed with the low nibble of s2d_unk3 ... s2d_unk6 (one
## per plane, the first 0 ends them) where the plane's bit is set, eight pixels to a byte
## (file_load_shape2d_expand), then through `palmap` (file_load_shape2d_palmap_apply).
static func parse_ega(data: PackedByteArray, palmap: PackedByteArray) -> StuntsSprite:
	var s := StuntsSprite.new()
	var w := data.decode_u16(0)
	s.height = data.decode_u16(2)
	s.anchor_x = data.decode_s16(4)
	s.anchor_y = data.decode_s16(6)
	s.pos_x = data.decode_u16(8)
	s.pos_y = data.decode_u16(10)
	s.width = w * 8
	var length := w * s.height
	var planes := data.slice(16)
	if (data[15] & 0xF0) == 0:
		var flip := (data[14] >> 4) & 0x0F
		var at := 0
		for j in 4:
			if flip & 1 and at + length <= planes.size():
				var plane := planes.slice(at, at + length)
				for y in s.height:
					for x in w:
						planes[at + y * w + x] = plane[x * s.height + y]
			at += length
			flip >>= 1
	s.pixels.resize(length * 8)
	if length == 0 or length > 8000:
		return s
	s.pixels.fill(data[13] >> 4)
	var src := 0
	for j in 4:
		var pattern := data[12 + j] & 0x0F
		if pattern == 0:
			break
		for k in length:
			var px := planes[src] if src < planes.size() else 0
			src += 1
			for l in 8:
				if px & 0x80:
					s.pixels[k * 8 + l] |= pattern
				px <<= 1
	for i in s.pixels.size():
		s.pixels[i] = palmap[s.pixels[i] & 0x0F] if s.pixels[i] < 16 else s.pixels[i]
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
		# the odd rows below height only (loc_32BBA: dx from 1 while dx < height), so an odd height ends
		# on the even pass
		for j in range(1, height, 2):
			for i in width:
				out[i + j * width] = src[((height + j) >> 1) + i * height]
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


## A picture from `image` in `palette`'s colours (the nearest of the first 255 to each pixel; one
## below half alpha see-through, TRANSPARENT), placed at (x, y): plugins' pictures.
static func from_image(image: Image, palette: PackedColorArray, x := 0, y := 0) -> StuntsSprite:
	var s := StuntsSprite.new()
	var img := image.duplicate() as Image
	if img.is_compressed():
		img.decompress()
	img.convert(Image.FORMAT_RGBA8)
	s.width = img.get_width()
	s.height = img.get_height()
	s.pos_x = x
	s.pos_y = y
	s.pixels.resize(s.width * s.height)
	var cache := {}
	for py in s.height:
		for px in s.width:
			var c := img.get_pixel(px, py)
			var index := TRANSPARENT
			if c.a >= 0.5:
				var rgb := c.to_rgba32() | 0xFF
				if cache.has(rgb):
					index = cache[rgb]
				else:
					var best := 0.0
					index = 0
					for i in mini(palette.size(), 255):
						var p := palette[i]
						var d := (p.r - c.r) * (p.r - c.r) + (p.g - c.g) * (p.g - c.g) + (p.b - c.b) * (p.b - c.b)
						if i == 0 or d < best:
							best = d
							index = i
					cache[rgb] = index
			s.pixels[py * s.width + px] = index
	return s
