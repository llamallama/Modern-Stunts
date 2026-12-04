class_name Bitmap8
extends RefCounted
## A picture in palette indices like the original's SPRITE, with a clip rect
## (left/top inclusive); the 2D routines of seg012.asm and seg013.asm.

var width := 0
var height := 0
var pixels := PackedByteArray()
var clip := Rect2i()
## Per pixel 0 or a LAYER_* value, empty when unused; drawing resets it (to
## LAYER_HIRES for a shape with `hires`), as drawing covers the 3D shapes.
var layer := PackedByteArray()
## The 3D picture (the GPU's shapes), `hires`, or the 3D picture over `hires`.
const LAYER_SCENE := 1
const LAYER_HIRES := 2
const LAYER_SCENE_HIRES := 3
## How much sharper `hires` is than the picture, across and down.
const HIRES := 2
## NativeBitmap makes the rectangle and masked copies when the library is
## there; else they go pixel by pixel here, or through Image.
static var _native := ClassDB.class_exists("NativeBitmap")
## The sharper picture (not in the original; RGBA8, HIRES times the size),
## shown where `layer` is LAYER_HIRES; null until a shape with one is drawn.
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


## sprite_1_unk2(x, y, w, h, colour): a filled rectangle, clipped.
func fill(x: int, y: int, w: int, h: int, color: int) -> void:
	var r := Rect2i(x, y, w, h).intersection(clip)
	var has_layer := not layer.is_empty()
	if _native:
		pixels = ClassDB.class_call_static("NativeBitmap", "fill", pixels, width, r, color)
		if has_layer:
			layer = ClassDB.class_call_static("NativeBitmap", "fill", layer, width, r, 0)
		return
	for py in range(r.position.y, r.end.y):
		var row := py * width
		for px in range(r.position.x, r.end.x):
			pixels[row + px] = color
			if has_layer:
				layer[row + px] = 0


## sub_35B76(x, y, w, h, colour): the rectangle's pixels xor colour, clipped.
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


## sprite_1_unk4(x1, y1, x2, y2, colour): an outline, x2 inclusive; the sides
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


## sprite_shape_to_1_alt: the shape opaque at its own position (s2d_pos_x,
## s2d_pos_y).
func put_shape(shape: StuntsSprite) -> void:
	_opaque(shape, shape.pos_x, shape.pos_y, Rect2i(0, 0, width, height))


## sprite_putimage (sprite_putimage_and_alt enters it with its own position):
## the shape opaque at (x, y), clipped.
func put_at(shape: StuntsSprite, x: int, y: int) -> void:
	_opaque(shape, x, y, clip)


## sprite_shape_to_1: the shape opaque at (x, y), unclipped (here: kept to the
## picture).
func put_shape_at(shape: StuntsSprite, x: int, y: int) -> void:
	_opaque(shape, x, y, Rect2i(0, 0, width, height))


## sprite_putimage_and (clipped) and putpixel_iconMask (unclipped; here kept
## to the picture): the picture's indices and-ed with the shape's.
func and_shape(shape: StuntsSprite, x: int, y: int, clipped: bool) -> void:
	_combine(shape, x, y, clip if clipped else Rect2i(0, 0, width, height), false)


## sprite_putimage_or (clipped) and putpixel_iconFillings (unclipped; here
## kept to the picture): the picture's indices or-ed with the shape's.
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


## sprite_clear_shape_alt: the shape moved to (x, y) and filled from the
## picture there (unclipped; here what lies outside is left alone).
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
	var r := Rect2i(x, y, shape.width, shape.height).intersection(keep)
	if not _native:
		_opaque_pixels(shape, x, y, r, mark)
		return
	var from := Rect2i(r.position - Vector2i(x, y), r.size)
	pixels = ClassDB.class_call_static("NativeBitmap", "copy", pixels, width, shape.pixels, shape.width, from, r.position)
	if not layer.is_empty():
		layer = ClassDB.class_call_static("NativeBitmap", "fill", layer, width, r, mark)


## The shape's part in `r` (inside the picture) copied pixel by pixel.
func _opaque_pixels(shape: StuntsSprite, x: int, y: int, r: Rect2i, mark: int) -> void:
	var has_layer := not layer.is_empty()
	for ty in range(r.position.y, r.end.y):
		for tx in range(r.position.x, r.end.x):
			pixels[ty * width + tx] = shape.pixels[(ty - y) * shape.width + tx - x]
			if has_layer:
				layer[ty * width + tx] = mark


static func _block(size: Vector2i, value: int) -> PackedByteArray:
	var bytes := PackedByteArray()
	bytes.resize(size.x * size.y)
	bytes.fill(value)
	return bytes


## `src` (R8) copied in at `to` where `mask` (LA8, same size) is opaque, kept
## to the picture; there the 3D layer is covered.
func put_masked(src: Image, mask: Image, to: Vector2i) -> void:
	var bytes := src.get_data()
	var shown := mask.get_data()
	var w := src.get_width()
	var has_layer := not layer.is_empty()
	if _native:
		pixels = ClassDB.class_call_static("NativeBitmap", "copy_masked", pixels, width, bytes, w, shown, to)
		if has_layer:
			var zeros := _block(src.get_size(), 0)
			layer = ClassDB.class_call_static("NativeBitmap", "copy_masked", layer, width, zeros, w, shown, to)
		return
	var r := Rect2i(to, src.get_size()).intersection(Rect2i(0, 0, width, height))
	for ty in range(r.position.y, r.end.y):
		for tx in range(r.position.x, r.end.x):
			var i := (ty - to.y) * w + tx - to.x
			if shown[i * 2 + 1] != 0:
				pixels[ty * width + tx] = bytes[i]
				if has_layer:
					layer[ty * width + tx] = 0


## sub_34526: the shape at its own position, 0xFF transparent (incnums maps
## the rest to themselves), unclipped (here: kept to the picture).
func put_shape_transparent(shape: StuntsSprite) -> void:
	_transparent(shape, shape.pos_x, shape.pos_y, Rect2i(0, 0, width, height))


## sprite_putimage_transparent: the shape at (x, y), 0xFF transparent, clipped.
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


## The shape's `hires` drawn into `hires` (`masked`: not where transparent);
## returns the layer value for its pixels, LAYER_HIRES or 0 without one.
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


## sprite_1_unk3's rows and pixel steps (byte_33646, byte_33652, byte_33656).
const _DISSOLVE_ROWS := [11, 5, 8, 2, 10, 4, 7, 1, 9, 3, 6, 0]
const _DISSOLVE_SKIP := [1, 3, 0, 2]
const _DISSOLVE_STEP := [3, 1, 4, 2]


## sprite_1_unk3(src, pass): pass 0-3 of sprite_blit_to_video's dissolve,
## every 12th row in _DISSOLVE_ROWS order, a quarter of each row from `src`.
## Both pictures have the same size.
func dissolve_pass(src: Bitmap8, pass_index: int) -> void:
	var mask := _dissolve_mask(width, height, pass_index, Vector2i.ONE)
	pixels = _copy_masked(pixels, src.pixels, mask)
	if layer.is_empty() and src.layer.is_empty():
		return
	if layer.is_empty():
		layer.resize(width * height)
	var zeros := _block(Vector2i(width, height), 0)
	if src.layer.is_empty():
		layer = _copy_masked(layer, zeros, mask)
		return
	layer = _copy_masked(layer, src.layer, mask)
	# hires is shown only where layer says so, so copying it at every passed
	# pixel shows the same picture as copying it at the hires ones
	var passed := _copy_masked(zeros, src.layer, mask)
	if passed.has(LAYER_HIRES) or passed.has(LAYER_SCENE_HIRES):
		ensure_hires()
		_dissolve_hires(src.hires, pass_index)
		hires_rev = next_rev()


## `src` copied into `dst` where `mask` (LA8, a pixel for each byte) is opaque.
func _copy_masked(dst: PackedByteArray, src: PackedByteArray, mask: Image) -> PackedByteArray:
	var w := mask.get_width()
	if _native:
		return ClassDB.class_call_static("NativeBitmap", "copy_masked", dst, w, src, w, mask.get_data(), Vector2i.ZERO)
	var h := mask.get_height()
	var image := Image.create_from_data(w, h, false, Image.FORMAT_R8, dst)
	image.blit_rect_mask(Image.create_from_data(w, h, false, Image.FORMAT_R8, src), mask, Rect2i(0, 0, w, h), Vector2i.ZERO)
	return image.get_data()


## The pass's pixels of `src` (as big as `hires`) copied into `hires`; the
## library takes its RGBA8 bytes as four mask bytes a pixel.
func _dissolve_hires(src: Image, pass_index: int) -> void:
	if not _native:
		var blocks := _dissolve_mask(width, height, pass_index, Vector2i(HIRES, HIRES))
		hires.blit_rect_mask(src, blocks, Rect2i(Vector2i.ZERO, hires.get_size()), Vector2i.ZERO)
		return
	var bytes := _dissolve_mask(width, height, pass_index, Vector2i(HIRES * 4, HIRES))
	var data := _copy_masked(hires.get_data(), src.get_data(), bytes)
	hires.set_data(hires.get_width(), hires.get_height(), false, Image.FORMAT_RGBA8, data)


static var _dissolve_masks := {}


## The pixels a dissolve pass copies, opaque in an LA8 image `scale` times
## the w by h picture's size.
static func _dissolve_mask(w: int, h: int, pass_index: int, scale: Vector2i) -> Image:
	var key := [w, h, pass_index, scale]
	if not _dissolve_masks.has(key):
		var bytes := _block(Vector2i(w * 2, h), 0)
		for at in _dissolve_points(w, h, pass_index):
			bytes[(at.y * w + at.x) * 2 + 1] = 0xFF
		var image := Image.create_from_data(w, h, false, Image.FORMAT_LA8, bytes)
		image.resize(w * scale.x, h * scale.y, Image.INTERPOLATE_NEAREST)
		_dissolve_masks[key] = image
	return _dissolve_masks[key]


## The points sprite_1_unk3's pass visits, in a w by h picture.
static func _dissolve_points(w: int, h: int, pass_index: int) -> Array[Vector2i]:
	var points: Array[Vector2i] = []
	var start := pass_index
	for e in range(11, -1, -1):
		var y: int = _DISSOLVE_ROWS[e]
		var row_phase := start
		while y < h:
			var left := w
			var x := 0
			var b := row_phase
			while true:
				b &= 3
				var skip: int = _DISSOLVE_SKIP[b]
				left -= skip
				if left <= 0:
					break
				x += skip
				points.append(Vector2i(x, y))
				var step: int = _DISSOLVE_STEP[b]
				x += step
				left -= step
				b += 1
			row_phase += 1
			y += 12
		start += 1
	return points


## font_draw_text: set bits in `fg`, the rest left alone; with `bg`,
## sub_345BC: unset bits of each glyph's whole bytes in `bg`.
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
