class_name Bitmap8
extends RefCounted
## A picture in palette indices, like the original's SPRITE (the screen, sprite_make_wnd windows):
## width x height bytes and a clip rectangle (sprite_set_1_size; left/top inclusive, right/bottom
## exclusive) that the fills keep to. The routines are the 2D ones of asmorig/seg012.asm and seg013.asm.

var width := 0
var height := 0
var pixels := PackedByteArray()
var clip := Rect2i()
## The 3D layer (draw_track_preview's shapes, which the GPU draws): 1 where the picture shows the
## layer's picture over its own colour, 2 where it shows `hires`, 3 where it shows the layer's picture
## over `hires`. Empty when unused; drawing on a
## pixel clears it there, as drawing over the original's shapes covers them (a shape with a `hires`
## sets 2 instead, and the copies and the dissolve carry `hires` along).
var layer := PackedByteArray()
## The layer's values: the 3D picture, `hires` (a shape's StuntsSprite.hires drawn there), or the 3D
## picture over `hires` (show_layer on a LAYER_HIRES pixel).
const LAYER_SCENE := 1
const LAYER_HIRES := 2
const LAYER_SCENE_HIRES := 3
## How much sharper `hires` is than the picture, across and down.
const HIRES := 2
## The sharper picture (RGBA8, HIRES times the size; not in the original): where `layer` is
## LAYER_HIRES its pixels show instead of the index. Null until a shape with one is drawn.
var hires: Image
## Goes up with every change of `hires` (MenuScreen uploads it again).
var hires_rev := 0
static var _rev := 0


func _init(w: int = 320, h: int = 200) -> void:
	width = w
	height = h
	pixels.resize(w * h)
	clip = Rect2i(0, 0, w, h)


## sprite_set_1_size(left, right, top, bottom).
func set_clip(left: int, right: int, top: int, bottom: int) -> void:
	clip = Rect2i(left, top, maxi(0, right - left), maxi(0, bottom - top)).intersection(Rect2i(0, 0, width, height))


func reset_clip() -> void:
	clip = Rect2i(0, 0, width, height)


## sprite_clear_1_color: the clip rectangle in one colour.
func clear(color: int) -> void:
	fill(clip.position.x, clip.position.y, clip.size.x, clip.size.y, color)


## sprite_1_unk2(x, y, w, h, colour): a filled rectangle, kept to the clip rectangle.
func fill(x: int, y: int, w: int, h: int, color: int) -> void:
	var r := Rect2i(x, y, w, h).intersection(clip)
	var has_layer := not layer.is_empty()
	for py in range(r.position.y, r.end.y):
		var row := py * width
		for px in range(r.position.x, r.end.x):
			pixels[row + px] = color
			if has_layer:
				layer[row + px] = 0


## sub_35B76(x, y, w, h, colour): the rectangle's pixels xor the colour, kept to the clip rectangle.
func xor_fill(x: int, y: int, w: int, h: int, color: int) -> void:
	var r := Rect2i(x, y, maxi(0, w), maxi(0, h)).intersection(clip)
	var has_layer := not layer.is_empty()
	for py in range(r.position.y, r.end.y):
		for px in range(r.position.x, r.end.x):
			pixels[py * width + px] ^= color
			if has_layer:
				layer[py * width + px] = 0


## The 3D layer shown over a rectangle (kept to the clip rectangle).
func show_layer(x: int, y: int, w: int, h: int) -> void:
	if layer.is_empty():
		layer.resize(width * height)
	var r := Rect2i(x, y, w, h).intersection(clip)
	for py in range(r.position.y, r.end.y):
		for px in range(r.position.x, r.end.x):
			var i := py * width + px
			layer[i] = LAYER_SCENE_HIRES if layer[i] == LAYER_HIRES else LAYER_SCENE


## sprite_1_unk4(x1, y1, x2, y2, colour): a rectangle's outline, x2 inclusive; the sides are
## y2 - y1 tall from y1, the bottom edge at y2.
func frame(x1: int, y1: int, x2: int, y2: int, color: int) -> void:
	var w := x2 - x1 + 1
	var h := y2 - y1
	if w > 0:
		fill(x1, y1, w, 1, color)
		fill(x1, y2, w, 1, color)
	if h > 0:
		fill(x1, y1, 1, h, color)
		fill(x2, y1, 1, h, color)


## sprite_shape_to_1_alt: the shape copied as it is (every index, no transparency) with its top
## left at its own position (s2d_pos_x, s2d_pos_y).
func put_shape(shape: StuntsSprite) -> void:
	_opaque(shape, shape.pos_x, shape.pos_y, Rect2i(0, 0, width, height))


## sprite_putimage (and sprite_putimage_and_alt, which enters it with its own position): the shape
## with its top left at (x, y), every index, kept to the clip rectangle.
func put_at(shape: StuntsSprite, x: int, y: int) -> void:
	_opaque(shape, x, y, clip)


## sprite_shape_to_1: the shape with its top left at (x, y), every index, not clipped (here: kept to
## the picture).
func put_shape_at(shape: StuntsSprite, x: int, y: int) -> void:
	_opaque(shape, x, y, Rect2i(0, 0, width, height))


## sprite_putimage_and (clipped) and putpixel_iconMask (not clipped; here kept to the picture): the
## picture's indices and-ed with the shape's.
func and_shape(shape: StuntsSprite, x: int, y: int, clipped: bool) -> void:
	_combine(shape, x, y, clip if clipped else Rect2i(0, 0, width, height), false)


## sprite_putimage_or (clipped) and putpixel_iconFillings (not clipped; here kept to the picture): the
## picture's indices or-ed with the shape's.
func or_shape(shape: StuntsSprite, x: int, y: int, clipped: bool) -> void:
	_combine(shape, x, y, clip if clipped else Rect2i(0, 0, width, height), true)


func _combine(shape: StuntsSprite, x: int, y: int, keep: Rect2i, use_or: bool) -> void:
	var has_layer := not layer.is_empty()
	for py in shape.height:
		var ty := y + py
		if ty < keep.position.y or ty >= keep.end.y:
			continue
		for px in shape.width:
			var tx := x + px
			if tx < keep.position.x or tx >= keep.end.x:
				continue
			var i := ty * width + tx
			var v := shape.pixels[py * shape.width + px]
			pixels[i] = (pixels[i] | v) if use_or else (pixels[i] & v)
			if has_layer:
				layer[i] = 0


## sprite_clear_shape_alt: the shape's position set to (x, y) and its pixels taken from the picture
## there (not clipped; here what lies outside the picture is left alone).
func read_shape(shape: StuntsSprite, x: int, y: int) -> void:
	shape.pos_x = x
	shape.pos_y = y
	for py in shape.height:
		var ty := y + py
		if ty < 0 or ty >= height:
			continue
		for px in shape.width:
			var tx := x + px
			if tx >= 0 and tx < width:
				shape.pixels[py * shape.width + px] = pixels[ty * width + tx]


func _opaque(shape: StuntsSprite, x: int, y: int, keep: Rect2i) -> void:
	var mark := _draw_hires(shape, x, y, keep, false)
	var has_layer := not layer.is_empty()
	for py in shape.height:
		var ty := y + py
		if ty < keep.position.y or ty >= keep.end.y:
			continue
		for px in shape.width:
			var tx := x + px
			if tx >= keep.position.x and tx < keep.end.x:
				pixels[ty * width + tx] = shape.pixels[py * shape.width + px]
				if has_layer:
					layer[ty * width + tx] = mark


## sub_34526: the shape at its own position, index 0xFF left out (incnums maps every other index to
## itself), not clipped (here: kept to the picture).
func put_shape_transparent(shape: StuntsSprite) -> void:
	_transparent(shape, shape.pos_x, shape.pos_y, Rect2i(0, 0, width, height))


## sprite_putimage_transparent: the shape with its top left at (x, y), index 0xFF left out, kept to
## the clip rectangle.
func put_transparent_at(shape: StuntsSprite, x: int, y: int) -> void:
	_transparent(shape, x, y, clip)


func _transparent(shape: StuntsSprite, x: int, y: int, keep: Rect2i) -> void:
	var mark := _draw_hires(shape, x, y, keep, true)
	var has_layer := not layer.is_empty()
	for py in shape.height:
		var ty := y + py
		if ty < keep.position.y or ty >= keep.end.y:
			continue
		for px in shape.width:
			var tx := x + px
			if tx < keep.position.x or tx >= keep.end.x:
				continue
			var v := shape.pixels[py * shape.width + px]
			if v != StuntsSprite.TRANSPARENT:
				pixels[ty * width + tx] = v
				if has_layer:
					layer[ty * width + tx] = mark


## The shape's `hires` put in `hires` where it is drawn at (x, y) within `keep` (`masked`: not where
## the shape is transparent); the layer value of the pixels drawn: LAYER_HIRES, or 0 without one.
func _draw_hires(shape: StuntsSprite, x: int, y: int, keep: Rect2i, masked: bool) -> int:
	if shape.hires == null:
		return 0
	var r := Rect2i(x, y, shape.width, shape.height).intersection(keep)
	if r.size.x <= 0 or r.size.y <= 0:
		return LAYER_HIRES
	ensure_hires()
	var image := shape.hires_at(HIRES)
	var src := Rect2i((r.position - Vector2i(x, y)) * HIRES, r.size * HIRES)
	if masked:
		hires.blit_rect_mask(image, image, src, r.position * HIRES)
	else:
		hires.blit_rect(image, src, r.position * HIRES)
	hires_rev = next_rev()
	return LAYER_HIRES


## `hires` and `layer` made when missing.
func ensure_hires() -> void:
	if layer.is_empty():
		layer.resize(width * height)
	if hires == null:
		hires = Image.create(width * HIRES, height * HIRES, false, Image.FORMAT_RGBA8)


static func next_rev() -> int:
	_rev += 1
	return _rev


## sprite_putimage: all of `src` copied over this picture (same size).
func copy_from(src: Bitmap8) -> void:
	pixels = src.pixels.duplicate()
	layer = src.layer.duplicate()
	hires = src.hires.duplicate() as Image if src.hires != null else null
	hires_rev = next_rev()


## The rows and pixel steps of sprite_1_unk3 (seg012.asm byte_33646, byte_33652, byte_33656).
const _DISSOLVE_ROWS := [11, 5, 8, 2, 10, 4, 7, 1, 9, 3, 6, 0]
const _DISSOLVE_SKIP := [1, 3, 0, 2]
const _DISSOLVE_STEP := [3, 1, 4, 2]


## sprite_1_unk3(src, pass): one of the four passes of the dissolve that sprite_blit_to_video draws
## a window with: every 12th row in the order of _DISSOLVE_ROWS, a quarter of each row's pixels
## copied from `src`; after passes 0 to 3 every pixel is copied once.
func dissolve_pass(src: Bitmap8, pass_index: int) -> void:
	var layers := not (layer.is_empty() and src.layer.is_empty())
	if layers and layer.is_empty():
		layer.resize(width * height)
	var src_layer := not src.layer.is_empty()
	var start := pass_index
	for e in range(11, -1, -1):
		var y: int = _DISSOLVE_ROWS[e]
		var row_phase := start
		while y < src.height:
			var left := src.width
			var x := 0
			var b := row_phase
			while true:
				b &= 3
				var skip: int = _DISSOLVE_SKIP[b]
				left -= skip
				if left <= 0:
					break
				x += skip
				pixels[y * width + x] = src.pixels[y * src.width + x]
				if layers:
					var v := src.layer[y * src.width + x] if src_layer else 0
					layer[y * width + x] = v
					if v == LAYER_HIRES or v == LAYER_SCENE_HIRES:
						ensure_hires()
						hires.blit_rect(src.hires, Rect2i(x * HIRES, y * HIRES, HIRES, HIRES), Vector2i(x, y) * HIRES)
						hires_rev = next_rev()
				var step: int = _DISSOLVE_STEP[b]
				x += step
				left -= step
				b += 1
			row_phase += 1
			y += 12
		start += 1


## font_draw_text: `text` with its top left at (x, y), set bits in `fg`, the rest left alone.
## sub_345BC: the same, but every bit of each glyph's rows (whole bytes) drawn, unset ones in `bg`.
func text(font: GameFont, s: String, x: int, y: int, fg: int, bg: int = -1) -> void:
	font.draw_indexed(self, s, x, y, fg, bg)


## The picture as RGB in `palette` (the screen shown).
func to_image(palette: PackedColorArray) -> Image:
	var rgb := PackedByteArray()
	rgb.resize(width * height * 3)
	var lut := PackedByteArray()
	lut.resize(256 * 3)
	for i in 256:
		var c: Color = palette[i] if i < palette.size() else Color.BLACK
		lut[i * 3] = c.r8
		lut[i * 3 + 1] = c.g8
		lut[i * 3 + 2] = c.b8
	for i in width * height:
		var p := pixels[i] * 3
		rgb[i * 3] = lut[p]
		rgb[i * 3 + 1] = lut[p + 1]
		rgb[i * 3 + 2] = lut[p + 2]
	return Image.create_from_data(width, height, false, Image.FORMAT_RGB8, rgb)
