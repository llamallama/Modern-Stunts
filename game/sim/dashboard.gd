class_name Dashboard
extends RefCounted
## The cockpit dashboard (setup_car_shapes, seg005; 2D routines of seg012) as
## LA8: L the palette index, A 0 where the 3D view shows through.

const WIDTH := 320
const HEIGHT := 200
const WINDOW_CACHE_MAX := 256
## NativeBitmap combines sprites when the library is there; else _combine
## goes pixel by pixel.
static var _native := ClassDB.class_exists("NativeBitmap")
const REQUIRED := ["dash", "ins1", "ins2", "ins3", "inm1", "inm3", "gbox", "gnab", "gnob", "dot ", "dota", "whl1", "whl2", "whl3"]

var car: CarData
var shapes := {}
## roofbmpheight: the 3D view's top row, 0 without a roof.
var roof_height := 0
## dashbmp_y: the 3D view's bottom row.
var view_bottom := HEIGHT
## dasm and dast over the live view at edge_rect (R the mask, G the top), else
## null; edge_mixes when a pixel there keeps some of the view's colour.
var edge: Image
var edge_rect := Rect2i()
var edge_mixes := false

var _images := {}
var _bases := {}
var _windows := {}
var _gear_windows := {}
var _key := ""
var image: Image


## `into` is a Dashboard, or a subclass of it, to fill in place of a new one.
static func load_for(dir: String, car_id: String, car_data: CarData, into: Dashboard = null) -> Dashboard:
	var d := into if into != null else Dashboard.new()
	d.car = car_data
	for prefix in ["STDA", "STDB"]:
		var res := ResFile.load_file(StuntsData.car_file(dir, "%s%s" % [prefix, car_id.to_upper()], ".PVS", ".VSH"))
		if res == null:
			return null
		for id in res.chunks:
			if not id.begins_with("!"):
				var sprite := StuntsSprite.parse(res.chunks[id])
				if sprite == null:
					return null
				d.shapes[id] = sprite
	for id: String in REQUIRED:
		if not d.shapes.has(id):
			return null
	if car_data.spd_center.y == 0:
		for digit in 10:
			if not d.shapes.has("dig%d" % digit):
				return null
	d.view_bottom = d.shapes["dash"].pos_y
	d.roof_height = d.shapes["roof"].height if d.shapes.has("roof") else 0
	if d._has_edge():
		d._make_edge()
	return d


## True when `image` changed. Each frame is composed whole, where the original
## redraws only what changed.
func update(steering: int, speed: int, rpm: int, knob: Vector2i, changing_gear: bool, gear_timer: int) -> bool:
	# var_4: steering / 8 towards zero; var_2 picks the wheel picture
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
		spd = clampi(spd, 0, car.spd_points.size() / 2 - 1)
	var rev := rpm >> 7
	if car.rev_num_points <= rev:
		rev = car.rev_num_points - 1
	rev = clampi(rev, 0, car.rev_points.size() / 2 - 1)
	var gear_shown := gear_box_shown(changing_gear, gear_timer)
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


## The gear box shows while shifting and 1.5 seconds after (car_fpsmul2).
static func gear_box_shown(changing_gear: bool, gear_timer: int) -> bool:
	return changing_gear or gear_timer != 0


## roof, dash, wheel and the dashboard's top edge (dasm cuts, dast ORs).
func _base(wheel: int) -> Image:
	if _bases.has(wheel):
		return _bases[wheel]
	var img := Image.create(WIDTH, HEIGHT, false, Image.FORMAT_LA8)
	if shapes.has("roof"):
		_copy(img, shapes["roof"], shapes["roof"].pos_x, shapes["roof"].pos_y)
	_copy(img, shapes["dash"], shapes["dash"].pos_x, shapes["dash"].pos_y)
	var w: StuntsSprite = shapes["whl%d" % (wheel + 1)]
	_copy(img, w, w.pos_x, w.pos_y)
	if _has_edge():
		_draw_edge(img)
	_bases[wheel] = img
	return img


## The edge, except that a live view pixel which keeps some of the view's
## colour is left open for the edge overlay.
func _draw_edge(img: Image) -> void:
	var view := _view_rect()
	var sprites := _edge_sprites_rect()
	for y in range(sprites.position.y, sprites.end.y):
		for x in range(sprites.position.x, sprites.end.x):
			var e := _edge_at(x, y)
			if e.x == 0:
				_put(img, x, y, e.y)
			elif not _mixes(e.x, e.y):
				continue
			elif view.has_point(Vector2i(x, y)):
				img.set_pixel(x, y, Color(0, 0, 0, 0))
			else:
				var under := roundi(img.get_pixel(x, y).r * 255.0)
				_put(img, x, y, (under & e.x) | e.y)


## True when a mask and top pixel keep some of the view's colour.
static func _mixes(mask: int, top: int) -> bool:
	return mask != 0 and (mask != 255 or top != 0)


## The edge (seg005): every frame the screen's colour index ANDs with dasm,
## then ORs with dast, each at its own place, over every row they cover.
func _make_edge() -> void:
	edge_rect = _edge_sprites_rect().intersection(_view_rect())
	if not edge_rect.has_area():
		return
	edge = Image.create(edge_rect.size.x, edge_rect.size.y, false, Image.FORMAT_RG8)
	for y in edge_rect.size.y:
		for x in edge_rect.size.x:
			var e := _edge_at(edge_rect.position.x + x, edge_rect.position.y + y)
			edge.set_pixel(x, y, Color8(e.x, e.y, 0))
			edge_mixes = edge_mixes or _mixes(e.x, e.y)


## dastbmp_y 0 means no edge (seg005).
func _has_edge() -> bool:
	return shapes.has("dasm") and shapes.has("dast") and shapes["dast"].pos_y != 0


## The 3D view's rows, between the roof and the dash.
func _view_rect() -> Rect2i:
	return Rect2i(0, roof_height, WIDTH, view_bottom - roof_height)


func _edge_sprites_rect() -> Rect2i:
	var dasm: StuntsSprite = shapes["dasm"]
	var dast: StuntsSprite = shapes["dast"]
	var both := Rect2i(dasm.pos_x, dasm.pos_y, dasm.width, dasm.height)
	both = both.merge(Rect2i(dast.pos_x, dast.pos_y, dast.width, dast.height))
	return both.intersection(Rect2i(0, 0, WIDTH, HEIGHT))


## dasm and dast at a screen pixel: 255 and 0 where a sprite does not reach.
func _edge_at(x: int, y: int) -> Vector2i:
	var dasm: StuntsSprite = shapes["dasm"]
	var dast: StuntsSprite = shapes["dast"]
	var e := Vector2i(255, 0)
	var at := Vector2i(x - dasm.pos_x, y - dasm.pos_y)
	if at.x >= 0 and at.y >= 0 and at.x < dasm.width and at.y < dasm.height:
		e.x = dasm.pixels[at.x + at.y * dasm.width]
	at = Vector2i(x - dast.pos_x, y - dast.pos_y)
	if at.x >= 0 and at.y >= 0 and at.x < dast.width and at.y < dast.height:
		e.y = dast.pixels[at.x + at.y * dast.width]
	return e


## whlsprite1: ins2 with the meters, and a turned wheel's rim over the dials.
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
		PreRenderLine.draw(img, car.spd_center.x, car.spd_center.y, car.spd_points[spd * 2], car.spd_points[spd * 2 + 1], index_color(car.needle_color))
	PreRenderLine.draw(img, car.rev_center.x, car.rev_center.y, car.rev_points[rev * 2], car.rev_points[rev * 2 + 1], index_color(car.needle_color))
	if wheel == 0:
		_and(img, shapes["inm1"], shapes["inm1"].pos_x, shapes["inm1"].pos_y)
		_or(img, shapes["ins1"], shapes["ins1"].pos_x, shapes["ins1"].pos_y)
	elif wheel == 2:
		_and(img, shapes["inm3"], shapes["inm3"].pos_x, shapes["inm3"].pos_y)
		_or(img, shapes["ins3"], shapes["ins3"].pos_x, shapes["ins3"].pos_y)
	if _windows.size() >= WINDOW_CACHE_MAX:
		_windows.clear()  # a digital speedometer has hundreds of readings
	_windows[key] = img
	return img


## The original reads an uninitialised "digit drawn" flag before the hundreds;
## here it starts false.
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


## whlsprite2: the gear box with the knob.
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


## Where _draw_dot puts the mark for `steering` (+-240).
func mark_at(steering: int) -> Vector2i:
	var turn := mini(absi(steering) >> 3, car.steering_dots.size() / 2 - 1)
	return _dot_at(-turn if steering < 0 else turn)


## For plugins: the centre of the circle through the straight and full-turn
## marks, else whl2's middle; not in the original.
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


## steeringdots for |turn|, mirrored about the straight mark for a left turn
## in byte arithmetic, as the original.
func _dot_at(turn: int) -> Vector2i:
	var dots := car.steering_dots
	var at := absi(turn) * 2
	var x := dots[at]
	if turn < 0:
		x = (x - ((x - dots[0]) * 2 & 0xFF)) & 0xFF
	return Vector2i(x, dots[at + 1])


func _draw_dot(img: Image, turn: int) -> void:
	var p := _dot_at(turn)
	var x := p.x
	var y := p.y
	var mask: StuntsSprite = shapes["dota"]
	var dot: StuntsSprite = shapes["dot "]
	_and(img, mask, x - mask.anchor_x, y - mask.anchor_y)
	_or(img, dot, x - dot.anchor_x, y - dot.anchor_y)


# sprite_putimage, sprite_putimage_and, sprite_putimage_or, clipped.

func _copy(img: Image, s: StuntsSprite, x: int, y: int) -> void:
	img.blit_rect(_image_of(s), Rect2i(0, 0, s.width, s.height), Vector2i(x, y))


func _and(img: Image, s: StuntsSprite, x: int, y: int) -> void:
	_combine(img, s, x, y, true)


func _or(img: Image, s: StuntsSprite, x: int, y: int) -> void:
	_combine(img, s, x, y, false)


func _combine(img: Image, s: StuntsSprite, x: int, y: int, use_and: bool) -> void:
	if _native:
		var data: PackedByteArray = ClassDB.class_call_static("NativeBitmap", "combine_la8", img.get_data(),
				img.get_width(), s.pixels, s.width, Vector2i(x, y), use_and)
		img.set_data(img.get_width(), img.get_height(), false, Image.FORMAT_LA8, data)
		return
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
	# the conversion keeps each index as L and makes A 255
	var img := Image.create_from_data(s.width, s.height, false, Image.FORMAT_L8, s.pixels)
	img.convert(Image.FORMAT_LA8)
	_images[s] = img
	return img


## LA8 set_pixel truncates r * 255, so aim for the middle of the step.
static func index_color(index: int) -> Color:
	return Color((index + 0.5) / 255.0, 0.0, 0.0, 1.0)


static func _put(img: Image, x: int, y: int, index: int) -> void:
	if x >= 0 and y >= 0 and x < img.get_width() and y < img.get_height():
		img.set_pixel(x, y, index_color(index))
