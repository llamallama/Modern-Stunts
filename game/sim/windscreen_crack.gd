class_name WindscreenCrack
extends RefCounted
## Windscreen cracks after a crash seen from inside (init_crak, seg003), from
## GAME.PRE's `crak` lines and `cinf` lines shown per stage (docs/formats.md).

const WIDTH := 320
const HEIGHT := 200

var lines: Array[Vector4i] = []
var stages: Array[int] = []


static func parse(crak: PackedByteArray, cinf: PackedByteArray) -> WindscreenCrack:
	var c := WindscreenCrack.new()
	for i in crak.size() / 8:
		c.lines.append(Vector4i(crak.decode_s16(i * 8), crak.decode_s16(i * 8 + 2), crak.decode_s16(i * 8 + 4), crak.decode_s16(i * 8 + 6)))
	if cinf.size() < 2:
		return c
	for i in mini(cinf.decode_s16(0), (cinf.size() - 2) / 2):
		c.stages.append(clampi(cinf.decode_s16(2 + i * 2), 0, c.lines.size()))
	return c


## A stage lasts fps / 7 frames.
func line_count(frames: int, fps: int) -> int:
	if stages.is_empty():
		return 0
	var stage := frames / maxi(fps / 7, 1)
	if stage >= stages.size():
		stage = stages.size() - 1
	return stages[stage]


## Each line in `line_color` between shadow lines a row above and below;
## `top` and `height` are the 3D view's rows (0 and 200 without dashboard).
func render(count: int, top: int, height: int, line_color: Color, shadow_color: Color) -> Image:
	var img := Image.create(WIDTH, HEIGHT, false, Image.FORMAT_RGBA8)
	for i in count:
		var l := lines[i]
		var y1 := l.y * height / 200
		var y2 := l.w * height / 200
		line(img, l.x, y1 + top - 1, l.z, y2 + top - 1, shadow_color)
		line(img, l.x, y1 + top + 1, l.z, y2 + top + 1, shadow_color)
		line(img, l.x, y1 + top, l.z, y2 + top, line_color)
	return img


## preRender_line (draw_line_related, putpixel_line1_maybe; seg012) with a
## 16 bit fraction from half a pixel; pixels off the picture are dropped.
static func line(img: Image, x1: int, y1: int, x2: int, y2: int, color: Color) -> void:
	if y1 > y2:
		var tx := x1
		x1 = x2
		x2 = tx
		var ty := y1
		y1 = y2
		y2 = ty
	if y1 == y2:
		for x in range(mini(x1, x2), maxi(x1, x2) + 1):
			_plot(img, x, y1, color)
		return
	var dy := y2 - y1
	var dx := x2 - x1
	if dx == 0:
		for i in dy + 1:
			_plot(img, x1, y1 + i, color)
		return
	var step := 1 if dx > 0 else -1
	var ax := absi(dx)
	if ax == dy:
		for i in dy + 1:
			_plot(img, x1 + step * i, y1 + i, color)
		return
	var x_major := ax > dy
	var major := ax if x_major else dy
	var minor := dy if x_major else ax
	var slope := _slope(minor, major)
	var frac := 0x8000
	if x_major:
		var y := y1
		var x := x1
		for i in major + 1:
			_plot(img, x, y, color)
			x += step
			frac += slope
			y += frac >> 16
			frac &= 0xFFFF
	else:
		var x := x1
		var y := y1
		for i in major + 1:
			_plot(img, x, y, color)
			y += 1
			frac += slope * step
			x += frac >> 16  # arithmetic shift: a borrow steps x back
			frac &= 0xFFFF


static func _slope(minor: int, major: int) -> int:
	var scaled := minor << 16
	var q := scaled / major
	if major >= 50 and (major >> 1) < scaled % major:
		q += 1
	return q


static func _plot(img: Image, x: int, y: int, color: Color) -> void:
	if x >= 0 and y >= 0 and x < img.get_width() and y < img.get_height():
		img.set_pixel(x, y, color)
