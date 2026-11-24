class_name WindscreenCrack
extends RefCounted
## Windscreen cracks after a crash seen from inside (init_crak, seg003), from
## GAME.PRE's `crak` lines and `cinf` lines shown per stage (docs/formats.md).

const WIDTH := 320
const HEIGHT := 200

## Lines read from `crak`: the real file has 77.
const MAX_LINES := 1024

var lines: Array[Vector4i] = []
var stages: Array[int] = []


static func parse(crak: PackedByteArray, cinf: PackedByteArray) -> WindscreenCrack:
	var c := WindscreenCrack.new()
	for i in mini(crak.size() / 8, MAX_LINES):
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


## preRender_line (seg012), 16 bit fraction from half a pixel; walks only
## the steps that land on the picture, so far lines are cheap.
static func line(img: Image, x1: int, y1: int, x2: int, y2: int, color: Color) -> void:
	if y1 > y2:
		var tx := x1
		x1 = x2
		x2 = tx
		var ty := y1
		y1 = y2
		y2 = ty
	var w := img.get_width()
	var h := img.get_height()
	if y1 == y2:
		var lo := maxi(mini(x1, x2), 0)
		for x in range(lo, mini(maxi(x1, x2), w - 1) + 1):
			_plot(img, x, y1, color)
		return
	var dy := y2 - y1
	var dx := x2 - x1
	if dx == 0:
		var rows := _span(y1, 1, h, dy + 1)
		for i in range(rows.x, rows.y + 1):
			_plot(img, x1, y1 + i, color)
		return
	var step := 1 if dx > 0 else -1
	var ax := absi(dx)
	if ax == dy:
		var both := _span(y1, 1, h, dy + 1)
		var cols := _span(x1, step, w, dy + 1)
		for i in range(maxi(both.x, cols.x), mini(both.y, cols.y) + 1):
			_plot(img, x1 + step * i, y1 + i, color)
		return
	var x_major := ax > dy
	var major := ax if x_major else dy
	var minor := dy if x_major else ax
	var slope := _slope(minor, major)
	# the other axis after i steps is the start plus the carries of i slopes
	if x_major:
		var run := _span(x1, step, w, major + 1)
		for i in range(run.x, run.y + 1):
			_plot(img, x1 + step * i, y1 + ((0x8000 + slope * i) >> 16), color)
	else:
		var run := _span(y1, 1, h, major + 1)
		for i in range(run.x, run.y + 1):
			_plot(img, x1 + ((0x8000 + slope * step * i) >> 16), y1 + i, color)


## The steps i in [0, count) with start + dir * i inside [0, size), as the
## first and last i; empty (first > last) when none.
static func _span(start: int, dir: int, size: int, count: int) -> Vector2i:
	if dir > 0:
		return Vector2i(maxi(0, -start), mini(count - 1, size - 1 - start))
	return Vector2i(maxi(0, start - size + 1), mini(count - 1, start))


static func _slope(minor: int, major: int) -> int:
	var scaled := minor << 16
	var q := scaled / major
	if major >= 50 and (major >> 1) < scaled % major:
		q += 1
	return q


static func _plot(img: Image, x: int, y: int, color: Color) -> void:
	if x >= 0 and y >= 0 and x < img.get_width() and y < img.get_height():
		img.set_pixel(x, y, color)
