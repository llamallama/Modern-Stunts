extends Control
## One view's minimap: the TrackShape in a corner, the followed car's arrow
## red, the other's blue, and the next path piece flashing yellow and white.

const MARGIN := 0.02
const PAD := 4.0
const WINDOW := 14.0  # tiles across a turning map
const TILES := 30.0

var _frame: Dictionary
var _shape: Dictionary
var _options: Dictionary


func _init() -> void:
	mouse_filter = Control.MOUSE_FILTER_IGNORE
	clip_contents = true


func show_frame(frame: Dictionary, shape: Dictionary, options: Dictionary) -> void:
	_frame = frame
	_shape = shape
	_options = options
	var area := (get_parent() as Control).size
	var side := roundf(float(options["size"]) / 100.0 * minf(area.x, area.y))
	var gap := roundf(MARGIN * minf(area.x, area.y))
	var corner := str(options["corner"])
	size = Vector2(side, side)
	position = Vector2(
		gap if corner.ends_with("left") else area.x - side - gap,
		gap if corner.begins_with("Top") else area.y - side - gap)
	queue_redraw()


func _draw() -> void:
	if _frame.is_empty():
		return
	draw_set_transform_matrix(Transform2D.IDENTITY)
	draw_rect(Rect2(Vector2.ZERO, size), Color(0, 0, 0, 0.5))
	var cars: Array = _frame["cars"]
	var followed: int = _frame["followed"]
	var me: Dictionary = cars[followed]
	var pos := _tile_pos(me["body"])
	var forward := _forward(me)
	var inner := size.x - 2 * PAD
	var turning := str(_options["turn"]) != "North up"
	var view: Transform2D
	var ppt: float
	if turning:
		ppt = inner / WINDOW
		var h := atan2(forward.x, -forward.y)
		view = Transform2D.IDENTITY.translated(-pos).scaled(Vector2(ppt, ppt)).rotated(-h).translated(size / 2)
	else:
		ppt = inner / TILES
		view = Transform2D.IDENTITY.scaled(Vector2(ppt, ppt)).translated(Vector2(PAD, PAD))
	draw_set_transform_matrix(view)
	var pieces: Array = _shape["pieces"]
	var width := maxf(0.45, 1.5 / ppt)
	var road := Color(0.8, 0.8, 0.8, 0.9)
	for p in pieces:
		for c in p["curves"]:
			draw_polyline(c, road, width, true)
		for d in p["dashes"]:
			draw_dashed_line(d[0], d[1], road, width * 0.6, width * 1.5)
	var bar: PackedVector2Array = _shape["start"]
	if bar.size() == 2:
		draw_line(bar[0], bar[1], Color.BLACK, width * 2.2)
		draw_line(bar[0], bar[1], Color.WHITE, width * 1.2)
	# Flashes three times a second, yellow (red going back) then white.
	var lit := fmod(float(_frame["time"]) * 3.0, 1.0) < 0.5
	var next: int = me["next_piece"]
	var yellow := Color(1.0, 0.9, 0.0) if not me["going_back"] else Color(1.0, 0.2, 0.15)
	if not lit:
		yellow = Color.WHITE
	if next >= 0 and next < pieces.size():
		_mark(pieces[next], yellow, width)
	var piece: int = me["piece"]
	var path: Array = _frame["path"]
	if piece >= 0 and piece < path.size() and path[piece]["fork"] >= 0 and path[piece]["fork"] < pieces.size():
		_mark(pieces[path[piece]["fork"]], Color(yellow, yellow.a * 0.6), width)
	if _options["opponent"] and cars.size() > 1:
		var other: Dictionary = cars[1 - followed]
		_arrow(_tile_pos(other["body"]), _forward(other), maxf(1.2, 12.0 / ppt), Color(0.3, 0.55, 1.0), width)
	_arrow(pos, forward, maxf(1.6, 16.0 / ppt), Color(0.95, 0.1, 0.1), width)
	draw_set_transform_matrix(Transform2D.IDENTITY)
	if turning and next >= 0 and next < pieces.size():
		var at := view * (pieces[next]["rect"] as Rect2).get_center()
		var box := Rect2(Vector2.ZERO, size).grow(-PAD)
		if not box.has_point(at):
			_chevron(at, yellow)


func _mark(piece: Dictionary, color: Color, width: float) -> void:
	draw_rect(piece["rect"], Color(color, color.a * 0.4))
	for c in piece["curves"]:
		draw_polyline(c, color, width * 1.3, true)


func _arrow(at: Vector2, f: Vector2, length: float, color: Color, width: float) -> void:
	var side := f.orthogonal() * length * 0.35
	var tip := at + f * length * 0.6
	var tail := at - f * length * 0.4
	var out := PackedVector2Array([tip, tail + side, tail - side])
	var line := PackedVector2Array([tip, tail + side, tail - side, tip])
	draw_colored_polygon(out, color)
	draw_polyline(line, Color.WHITE, width * 0.6, true)


func _chevron(at: Vector2, color: Color) -> void:
	var centre := size / 2
	var dir := (at - centre).normalized()
	var half := size / 2 - Vector2(PAD + 5, PAD + 5)
	var scale := minf(half.x / maxf(absf(dir.x), 0.001), half.y / maxf(absf(dir.y), 0.001))
	var tip := centre + dir * scale
	var side := dir.orthogonal() * 5.0
	var points := PackedVector2Array([tip + dir * 4.0, tip - dir * 5.0 + side, tip - dir * 5.0 - side])
	draw_colored_polygon(points, Color(color, 1.0))


## Original units (x east, Z north) to tile units (y south).
static func _tile_pos(body: Vector3) -> Vector2:
	return Vector2(body.x / 1024.0, 30.0 - body.z / 1024.0)


## The car's facing on the map: heading 0 is north, a quarter turn is east.
static func _forward(car: Dictionary) -> Vector2:
	var h: float = car["heading"]
	return Vector2(sin(h), -cos(h))
