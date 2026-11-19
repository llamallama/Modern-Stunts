class_name Dashboard
extends RefCounted
## The first-person dashboard (setup_car_shapes in asmorig/seg005.asm, with the
## 2D routines of seg012.asm), drawn as a 320x200 picture of palette indices.
##
## The car's STDA<car>.PVS holds dash, roof, dast/dasm, whl1-3, ins1-3, inm1/inm3
## and gbox (loaded through parse_shape2d, which only run-length codes the
## pixels, so the raw pixels stand for them); STDB<car>.PVS holds gnob/gnab (the
## gear knob and its mask), dot /dota (the steering mark and its mask) and dig0-9.
## Every frame is composed from scratch: the original redraws only what changed,
## and each of its redraws puts back what the last one covered.
##
## Images are LA8: L is the palette index, A is 0 where the 3D view shows through.

const WIDTH := 320
const HEIGHT := 200
## meter_needle_color = dialog_fnt_colour, which dseg.asm initialises to 15.
const NEEDLE_COLOR := 15

var car: CarData
var shapes := {}
## roofbmpheight: the height of `roof`, 0 without one. The 3D view's top row.
var roof_height := 0
## dashbmp_y: the y position of `dash`. The 3D view's bottom row.
var view_bottom := HEIGHT

var _images := {}
var _bases := {}
var _windows := {}
const WINDOW_CACHE_MAX := 256
var _gear_windows := {}
var _key := ""
var image: Image


static func load_for(dir: String, car_id: String, car_data: CarData) -> Dashboard:
	var d := Dashboard.new()
	d.car = car_data
	for prefix in ["STDA", "STDB"]:
		var res := ResFile.load_file(StuntsData.car_file(dir, "%s%s" % [prefix, car_id.to_upper()], ".PVS", ".VSH"))
		if res == null:
			return null
		for id in res.chunks:
			if not id.begins_with("!"):
				d.shapes[id] = StuntsSprite.parse(res.chunks[id])
	if not d.shapes.has("dash"):
		return null
	d.view_bottom = d.shapes["dash"].pos_y
	d.roof_height = d.shapes["roof"].height if d.shapes.has("roof") else 0
	return d


## The image for these car values, or the last one when nothing visible changed.
## Returns true when `image` is new.
func update(steering: int, speed: int, rpm: int, knob: Vector2i, changing_gear: bool, gear_timer: int) -> bool:
	# var_4: the steering angle over 8 towards zero; var_2 picks the wheel picture
	var turn := absi(steering) >> 3
	if steering < 0:
		turn = -turn
	var wheel := 1
	if turn < -10:
		wheel = 0
	elif turn > 10:
		wheel = 2
	var mode := 2  # spdcenter.y2 == -1: no speedometer
	var spd := 0
	if car.spd_center.y == 0:
		mode = 1
		spd = speed >> 8
	elif car.spd_center.y != -1:
		mode = 0
		spd = speed / 0x280
		if car.spd_num_points <= spd:
			spd = car.spd_num_points - 1
	var rev := rpm >> 7
	if car.rev_num_points <= rev:
		rev = car.rev_num_points - 1
	# the gear box shows while a shift runs and for 1.5 seconds after (car_fpsmul2)
	var gear_shown := changing_gear or gear_timer != 0
	var key := "%d/%d/%d/%d/%s" % [wheel, spd, rev, turn, ("%d,%d" % [knob.x, knob.y]) if gear_shown else "-"]
	if key == _key:
		return false
	_key = key
	var frame := _base(wheel).duplicate() as Image
	var window: StuntsSprite = shapes["ins2"]
	frame.blit_rect(_window(wheel, mode, spd, rev), Rect2i(0, 0, window.width, window.height), Vector2i(window.pos_x, window.pos_y))
	if gear_shown:
		var box: StuntsSprite = shapes["gbox"]
		frame.blit_rect(_gear_window(knob), Rect2i(0, 0, box.width, box.height), Vector2i(box.pos_x, box.pos_y))
	_draw_dot(frame, turn)
	image = frame
	return true


## roof, dash and the wheel picture, and the top edge of the dashboard (dast
## OR-ed over the 3D view after dasm has cut it out of the picture).
func _base(wheel: int) -> Image:
	if _bases.has(wheel):
		return _bases[wheel]
	var img := Image.create(WIDTH, HEIGHT, false, Image.FORMAT_LA8)
	if shapes.has("roof"):
		_copy(img, shapes["roof"], shapes["roof"].pos_x, shapes["roof"].pos_y)
	_copy(img, shapes["dash"], shapes["dash"].pos_x, shapes["dash"].pos_y)
	var w: StuntsSprite = shapes["whl%d" % (wheel + 1)]
	_copy(img, w, w.pos_x, w.pos_y)
	if shapes.has("dast") and shapes.has("dasm"):
		_draw_edge(img, shapes["dast"], shapes["dasm"])
	_bases[wheel] = img
	return img


## The mask is 0 where the picture covers the view and 255 where the view stays
## (the view pixel is AND-ed with it, then dast is OR-ed over it). A pixel that
## is neither would mix the view's colour in, which a flat overlay cannot show;
## the data is checked for it.
func _draw_edge(img: Image, dast: StuntsSprite, dasm: StuntsSprite) -> void:
	var mixed := 0
	for j in dasm.height:
		for i in dasm.width:
			var m := dasm.pixels[i + j * dasm.width]
			var di := i + dasm.pos_x - dast.pos_x
			var dj := j + dasm.pos_y - dast.pos_y
			var d := 0
			if di >= 0 and dj >= 0 and di < dast.width and dj < dast.height:
				d = dast.pixels[di + dj * dast.width]
			if m == 0:
				_put(img, i + dasm.pos_x, j + dasm.pos_y, d)
			elif m != 255 or d != 0:
				mixed += 1
				_put(img, i + dasm.pos_x, j + dasm.pos_y, d)
	if mixed > 0:
		push_warning("dashboard: %d edge pixels mix the 3D view's colour in (dasm/dast)" % mixed)


## whlsprite1: ins2 with the speed and rev indicators on it, and for a turned
## wheel the part of the rim that covers the dials (inm masks it out, ins draws it).
func _window(wheel: int, mode: int, spd: int, rev: int) -> Image:
	var key := "%d/%d/%d/%d" % [wheel, mode, spd, rev]
	if _windows.has(key):
		return _windows[key]
	var ins2: StuntsSprite = shapes["ins2"]
	var img := Image.create(ins2.width, ins2.height, false, Image.FORMAT_LA8)
	_copy(img, ins2, 0, 0)
	if mode == 1:
		_draw_digits(img, spd)
	elif mode == 0:
		WindscreenCrack.line(img, car.spd_center.x, car.spd_center.y, car.spd_points[spd * 2], car.spd_points[spd * 2 + 1], _index_color(NEEDLE_COLOR))
	WindscreenCrack.line(img, car.rev_center.x, car.rev_center.y, car.rev_points[rev * 2], car.rev_points[rev * 2 + 1], _index_color(NEEDLE_COLOR))
	if wheel == 0:
		_and(img, shapes["inm1"], shapes["inm1"].pos_x, shapes["inm1"].pos_y)
		_or(img, shapes["ins1"], shapes["ins1"].pos_x, shapes["ins1"].pos_y)
	elif wheel == 2:
		_and(img, shapes["inm3"], shapes["inm3"].pos_x, shapes["inm3"].pos_y)
		_or(img, shapes["ins3"], shapes["ins3"].pos_x, shapes["ins3"].pos_y)
	if _windows.size() >= WINDOW_CACHE_MAX:
		_windows.clear()  # a digital speedometer has hundreds of readings per wheel: keep the cache small
	_windows[key] = img
	return img


## The digital speedometer: hundreds (1 or 2, drawn when there are any), tens
## (drawn after a hundreds digit or when not 0) and units, ORed at the car's
## digit positions. The original tests an uninitialised stack variable for
## "a digit was drawn" before the hundreds digit; here it starts as false.
func _draw_digits(img: Image, value: int) -> void:
	var drawn := false
	var hundreds := 0
	if value >= 200:
		hundreds = 2
		value -= 200
	elif value >= 100:
		hundreds = 1
		value -= 100
	if hundreds != 0:
		_or(img, shapes["dig%d" % hundreds], car.spd_points[0], car.spd_points[1])
		drawn = true
	var tens := value / 10
	if tens != 0 or drawn:
		_or(img, shapes["dig%d" % tens], car.spd_points[2], car.spd_points[3])
		value -= tens * 10
	_or(img, shapes["dig%d" % value], car.spd_points[4], car.spd_points[5])


## whlsprite2: the gear box picture with the knob on it at the car's knob position.
func _gear_window(knob: Vector2i) -> Image:
	var key := "%d,%d" % [knob.x, knob.y]
	if _gear_windows.has(key):
		return _gear_windows[key]
	var box: StuntsSprite = shapes["gbox"]
	var img := Image.create(box.width, box.height, false, Image.FORMAT_LA8)
	_copy(img, box, 0, 0)
	var mask: StuntsSprite = shapes["gnab"]
	var knob_shape: StuntsSprite = shapes["gnob"]
	_and(img, mask, knob.x - mask.anchor_x, knob.y - mask.anchor_y)
	_or(img, knob_shape, knob.x - knob_shape.anchor_x, knob.y - knob_shape.anchor_y)
	_gear_windows[key] = img
	return img


## The steering mark's place for `steering` (+-240) in the 320x200 picture, as _draw_dot puts it.
func mark_at(steering: int) -> Vector2i:
	var turn := absi(steering) >> 3
	var dots := car.steering_dots
	var at := mini(turn, dots.size() / 2 - 1) * 2
	var x := dots[at]
	if steering < 0 and turn != 0:
		x = (x - ((x - dots[0]) * 2 & 0xFF)) & 0xFF
	return Vector2i(x, dots[at + 1])


## The steering wheel's centre in the 320x200 picture (for plugins; the original keeps none): on
## the straight-ahead mark's column, about which the marks mirror, where the circle through that mark
## and the last one (a full turn) has its centre; the middle of the straight wheel's picture (whl2)
## when they make no circle below the mark. Its radius is the distance to the straight-ahead mark.
func wheel_centre() -> Vector2:
	var dots := car.steering_dots
	var last := (dots.size() / 2 - 1) * 2
	var top := Vector2(dots[0], dots[1])
	var side := Vector2(dots[last], dots[last + 1])
	if side.y > top.y:
		var y := (pow(side.x - top.x, 2.0) + side.y * side.y - top.y * top.y) / (2.0 * (side.y - top.y))
		if y > top.y and y < HEIGHT * 2:
			return Vector2(top.x, y)
	var whl: StuntsSprite = shapes.get("whl2")
	if whl != null:
		return Vector2(whl.pos_x + whl.width / 2.0, whl.pos_y + whl.height / 2.0)
	return Vector2(top.x, view_bottom)


## The mark on the steering wheel: from the steeringdots pair for |turn|, mirrored
## about the straight-ahead mark for a left turn (byte arithmetic as in the original).
func _draw_dot(img: Image, turn: int) -> void:
	var dots := car.steering_dots
	var at := absi(turn) * 2
	var x := dots[at]
	var y := dots[at + 1]
	if turn < 0:
		x = (x - ((x - dots[0]) * 2 & 0xFF)) & 0xFF
	var mask: StuntsSprite = shapes["dota"]
	var dot: StuntsSprite = shapes["dot "]
	_and(img, mask, x - mask.anchor_x, y - mask.anchor_y)
	_or(img, dot, x - dot.anchor_x, y - dot.anchor_y)


# sprite_putimage (copy), sprite_putimage_and and sprite_putimage_or, all clipped to the picture.

func _copy(img: Image, s: StuntsSprite, x: int, y: int) -> void:
	img.blit_rect(_image_of(s), Rect2i(0, 0, s.width, s.height), Vector2i(x, y))


func _and(img: Image, s: StuntsSprite, x: int, y: int) -> void:
	_combine(img, s, x, y, true)


func _or(img: Image, s: StuntsSprite, x: int, y: int) -> void:
	_combine(img, s, x, y, false)


func _combine(img: Image, s: StuntsSprite, x: int, y: int, use_and: bool) -> void:
	for j in s.height:
		var dy := y + j
		if dy < 0 or dy >= img.get_height():
			continue
		for i in s.width:
			var dx := x + i
			if dx < 0 or dx >= img.get_width():
				continue
			var dest := roundi(img.get_pixel(dx, dy).r * 255.0)
			var src := s.pixels[i + j * s.width]
			_put(img, dx, dy, (dest & src) if use_and else (dest | src))


func _image_of(s: StuntsSprite) -> Image:
	if _images.has(s):
		return _images[s]
	var data := PackedByteArray()
	data.resize(s.width * s.height * 2)
	for i in s.width * s.height:
		data[i * 2] = s.pixels[i]
		data[i * 2 + 1] = 255
	var img := Image.create_from_data(s.width, s.height, false, Image.FORMAT_LA8, data)
	_images[s] = img
	return img


## set_pixel on an LA8 image stores r * 255 truncated, so aim for the middle of the step.
static func _index_color(index: int) -> Color:
	return Color((index + 0.5) / 255.0, 0.0, 0.0, 1.0)


static func _put(img: Image, x: int, y: int, index: int) -> void:
	if x >= 0 and y >= 0 and x < img.get_width() and y < img.get_height():
		img.set_pixel(x, y, _index_color(index))
