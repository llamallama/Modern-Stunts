class_name PreRenderLine
extends RefCounted
## The original's line routine (preRender_line, seg012) for the crack and the
## dashboard's needles.


## preRender_line (seg012), 16 bit fraction from half a pixel; walks only
## the steps that land on the picture, so far lines are cheap.
static func draw(img: Image, x1: int, y1: int, x2: int, y2: int, color: Color) -> void:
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
