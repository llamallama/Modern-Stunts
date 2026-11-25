class_name StuntsSprite
extends RefCounted
## A 2D shape (SHAPE2D; format in docs/formats.md).

const TRANSPARENT := 0xFF
## The most pixels a picture may have.
const MAX_PIXELS := 1 << 20

var width := 0
var height := 0
## s2d_unk1/2: the point in the picture that the blit puts at its target.
var anchor_x := 0
var anchor_y := 0
## s2d_pos_x/y: on the screen, or in its window.
var pos_x := 0
var pos_y := 0
var pixels := PackedByteArray()
## A sharper picture (ViewRegistry.set_picture), a whole multiple of the size;
## not in the original.
var hires: Image
var _hires_at := {}


func hires_scale() -> int:
	return hires.get_width() / width if hires != null and width > 0 else 0


## Resized to the nearest pixel and cached.
func hires_at(scale: int) -> Image:
	if hires == null or hires_scale() == scale:
		return hires
	if not _hires_at.has(scale):
		var image := hires.duplicate() as Image
		image.resize(width * scale, height * scale, Image.INTERPOLATE_NEAREST)
		_hires_at[scale] = image
	return _hires_at[scale]



static func parse(data: PackedByteArray) -> StuntsSprite:
	if data.size() < 16:
		return null
	var s := StuntsSprite.new()
	s.width = data.decode_u16(0)
	s.height = data.decode_u16(2)
	s.anchor_x = data.decode_s16(4)
	s.anchor_y = data.decode_s16(6)
	s.pos_x = data.decode_u16(8)
	s.pos_y = data.decode_u16(10)
	if s.width * s.height > MAX_PIXELS:
		return null
	s.pixels = data.slice(16, 16 + s.width * s.height)
	s.pixels.resize(s.width * s.height)
	s.pixels = _unflip(s.pixels, s.width, s.height, data[14], data[15])
	if ViewRegistry.current != null:
		s.hires = ViewRegistry.current.picture_for(data, s)
	return s


## An EGA .PES shape as file_load_shape2d makes it (format in docs/formats.md),
## through `palmap` (file_load_shape2d_palmap_apply).
static func parse_ega(data: PackedByteArray, palmap: PackedByteArray) -> StuntsSprite:
	var s := StuntsSprite.new()
	if data.size() < 16:
		return s
	var w := data.decode_u16(0)
	s.height = data.decode_u16(2)
	s.anchor_x = data.decode_s16(4)
	s.anchor_y = data.decode_s16(6)
	s.pos_x = data.decode_u16(8)
	s.pos_y = data.decode_u16(10)
	s.width = w * 8
	var length := w * s.height
	if length > 8000:
		s.width = 0
		s.height = 0
		return s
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
	if length == 0:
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


## file_unflip_shape2d (seg012): unk5's high nibble 1 is column by column,
## 2 two interlaced halves; only when unk6's high nibble is 0.
static func _unflip(src: PackedByteArray, width: int, height: int, unk5: int, unk6: int) -> PackedByteArray:
	if (unk6 & 0xF0) != 0:
		return src
	var flag := unk5 >> 4
	if flag == 0 or flag >= 4:
		return src
	var out := src.duplicate()
	if flag == 3:
		# fliptype2: row pairs read with steps ceil(h/2) then h/2
		var di := 0
		var j := 0
		while j < height:
			var at := j >> 1
			for step in [(height + 1) >> 1, height >> 1]:
				if j == height:
					break
				for i in width:
					out[di] = src[at] if at < src.size() else 0
					di += 1
					at += step
				j += 1
	elif flag == 1:
		for j in height:
			for i in width:
				out[i + j * width] = src[j + i * height]
	elif flag == 2:
		for j in range(0, height, 2):
			for i in width:
				out[i + j * width] = src[(j >> 1) + i * height]
		# loc_32BBA: odd rows only below height, so an odd height ends on
		# the even pass
		for j in range(1, height, 2):
			for i in width:
				out[i + j * width] = src[((height + j) >> 1) + i * height]
	return out


## shape_op_explosion (seg012): scaled by `scale` / 256 in 8.8 steps, anchor at
## (x, y), clipped; {x, y, image} of what is drawn, {} for nothing.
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


## Plugins' pictures: the nearest of the palette's first 255 colours; below
## half alpha is TRANSPARENT.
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
					for i in mini(palette.size(), TRANSPARENT):
						var p := palette[i]
						var d := (p.r - c.r) * (p.r - c.r) + (p.g - c.g) * (p.g - c.g) + (p.b - c.b) * (p.b - c.b)
						if i == 0 or d < best:
							best = d
							index = i
					cache[rgb] = index
			s.pixels[py * s.width + px] = index
	return s
