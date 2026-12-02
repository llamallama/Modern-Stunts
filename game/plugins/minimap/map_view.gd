extends Control
## One view's minimap: the TrackShape in a corner, the cars' arrows, and the
## next path piece flashing while the car is lost, with option assist on.

## Design choices: the gap to the view's edge, the inner pad in pixels, and
## the tiles across a turning map.
const MARGIN := 0.02
const PAD := 4.0
const WINDOW := 14.0
## The track's size in tiles; track_shape.gd keeps the same value.
const TILES := 30.0
## Design choice, in pixels: the off-screen arrow's tip, back and half width.
const CHEVRON_TIP := 4.0
const CHEVRON_BACK := 5.0
const CHEVRON_HALF_WIDTH := 5.0
## Design choice, in seconds: a crash, or driving off the path, before the
## next tile shows.
const CRASH_DELAY := 1.5
const OFF_GRACE := 0.75

var _frame: Dictionary
var _shape: Dictionary
var _options: Dictionary
## The next tile shows while the car is lost: from a crash, a wrong turn or
## leaving the path until it reaches one of _goal.
var _lost := false
var _from := -1
var _goal := {}
var _crash_at := -1.0
var _off_for := 0.0
var _last_time := -1.0
var _respawned: Variant = null
## Tile -> how many path pieces cover it, for the path it was counted on.
var _cover := {}
var _cover_path: Array = []
var _flying := false
## The road, drawn at pixel scale only when its shape or scale changes; each
## frame just moves it. _marks redraws every frame: arrows and the next tile.
var _track := Node2D.new()
var _marks := Node2D.new()
## The shape and scale the road was last drawn with.
var _drawn_shape: Dictionary
var _drawn_scale := Transform2D()


func _init() -> void:
	mouse_filter = Control.MOUSE_FILTER_IGNORE
	clip_contents = true
	_track.draw.connect(_draw_track)
	_marks.draw.connect(_draw_marks)
	add_child(_track)
	add_child(_marks)


func show_frame(frame: Dictionary, shape: Dictionary, options: Dictionary) -> void:
	_frame = frame
	_shape = shape
	_options = options
	var t := float(frame["time"])
	if t < _last_time:
		_reset_lost()
	var dt := clampf(t - _last_time, 0.0, 0.25) if _last_time >= 0.0 else 0.0
	_last_time = t
	var me: Dictionary = frame["cars"][frame["followed"]]
	_track_lost(me, t, dt)
	var area := (get_parent() as Control).size
	var side := roundf(float(options["size"]) / 100.0 * minf(area.x, area.y))
	var gap := roundf(MARGIN * minf(area.x, area.y))
	var corner := str(options["corner"])
	size = Vector2(side, side)
	position = Vector2(
		gap if corner.ends_with("left") else area.x - side - gap,
		gap if corner.begins_with("Top") else area.y - side - gap)
	var to_px := _track_scale()
	if not is_same(_shape, _drawn_shape) or to_px != _drawn_scale:
		_drawn_shape = _shape
		_drawn_scale = to_px
		_track.queue_redraw()
	_track.transform = _track_motion(_tile_pos(me["body"]), _forward(me))
	_marks.queue_redraw()


func _draw() -> void:
	draw_rect(Rect2(Vector2.ZERO, size), Color(0, 0, 0, 0.5))


func _turning() -> bool:
	return str(_options["turn"]) != "North up"


## Pixels per tile.
func _ppt() -> float:
	return (size.x - 2 * PAD) / (WINDOW if _turning() else TILES)


func _line_width() -> float:
	return maxf(0.45 * _ppt(), 1.5)


## Tiles to the track layer's pixels: scaled only, plus the pad when North up.
func _track_scale() -> Transform2D:
	var scaled := Transform2D.IDENTITY.scaled(Vector2(_ppt(), _ppt()))
	return scaled if _turning() else scaled.translated(Vector2(PAD, PAD))


## The track layer's transform: turning maps keep the car at the centre.
func _track_motion(pos: Vector2, forward: Vector2) -> Transform2D:
	if not _turning():
		return Transform2D.IDENTITY
	var h := atan2(forward.x, -forward.y)
	return Transform2D.IDENTITY.translated(-pos * _ppt()).rotated(-h).translated(size / 2)


## Points go to pixels here, so lines keep a one-pixel soft edge at any zoom.
func _draw_track() -> void:
	if _shape.is_empty():
		return
	var to_px := _track_scale()
	var width := _line_width()
	var road := Color(0.8, 0.8, 0.8)
	for p in _shape["pieces"]:
		for c in p["curves"]:
			_track.draw_polyline(to_px * (c as PackedVector2Array), road, width, true)
		for d in p["dashes"]:
			_track.draw_dashed_line(to_px * (d[0] as Vector2), to_px * (d[1] as Vector2), road, width * 0.6, width * 1.5)
	var bar: PackedVector2Array = _shape["start"]
	if bar.size() == 2:
		_track.draw_line(to_px * bar[0], to_px * bar[1], Color.BLACK, width * 2.2)
		_track.draw_line(to_px * bar[0], to_px * bar[1], Color.WHITE, width * 1.2)


func _draw_marks() -> void:
	if _frame.is_empty():
		return
	var cars: Array = _frame["cars"]
	var followed: int = _frame["followed"]
	var me: Dictionary = cars[followed]
	var pos := _tile_pos(me["body"])
	var forward := _forward(me)
	var turning := _turning()
	var ppt := _ppt()
	var view := _track_motion(pos, forward) * _track_scale()
	var pieces: Array = _shape["pieces"]
	var width := _line_width()
	# Flashes three times a second, yellow (red going back) then white.
	var lit := fmod(float(_frame["time"]) * 3.0, 1.0) < 0.5
	var next: int = me["next_piece"]
	var yellow := Color(1.0, 0.9, 0.0) if not me["going_back"] else Color(1.0, 0.2, 0.15)
	if not lit:
		yellow = Color.WHITE
	var shown := bool(_options["assist"]) and _lost and not _flying
	if shown and next >= 0 and next < pieces.size():
		_mark(view, pieces[next], yellow, width)
	var piece: int = me["piece"]
	var path: Array = _frame["path"]
	if shown and piece >= 0 and piece < path.size() and path[piece]["fork"] >= 0 and path[piece]["fork"] < pieces.size():
		_mark(view, pieces[path[piece]["fork"]], Color(yellow, yellow.a * 0.6), width)
	if _options["opponent"] and cars.size() > 1:
		var other: Dictionary = cars[1 - followed]
		_arrow(view, _tile_pos(other["body"]), _forward(other), maxf(1.2 * ppt, 12.0), Color(0.3, 0.55, 1.0), width)
	_arrow(view, pos, forward, maxf(1.6 * ppt, 16.0), Color(0.95, 0.1, 0.1), width)
	if shown and turning and next >= 0 and next < pieces.size():
		var at := view * (pieces[next]["rect"] as Rect2).get_center()
		var box := Rect2(Vector2.ZERO, size).grow(-PAD)
		if not box.has_point(at):
			_chevron(at, yellow)


func _mark(view: Transform2D, piece: Dictionary, color: Color, width: float) -> void:
	var r: Rect2 = piece["rect"]
	var corners := PackedVector2Array([r.position, Vector2(r.end.x, r.position.y), r.end, Vector2(r.position.x, r.end.y)])
	_marks.draw_colored_polygon(view * corners, Color(color, color.a * 0.4))
	for c in piece["curves"]:
		_marks.draw_polyline(view * (c as PackedVector2Array), color, width * 1.3, true)


## A car's arrow at `at` (tiles) facing `f`, `length` pixels long.
func _arrow(view: Transform2D, at: Vector2, f: Vector2, length: float, color: Color, width: float) -> void:
	var centre := view * at
	var dir := view.basis_xform(f).normalized()
	var side := dir.orthogonal() * length * 0.35
	var tip := centre + dir * length * 0.6
	var tail := centre - dir * length * 0.4
	_marks.draw_colored_polygon(PackedVector2Array([tip, tail + side, tail - side]), color)
	_marks.draw_polyline(PackedVector2Array([tip, tail + side, tail - side, tip]), Color.WHITE, width * 0.6, true)


func _chevron(at: Vector2, color: Color) -> void:
	var centre := size / 2
	var dir := (at - centre).normalized()
	var half := size / 2 - Vector2(PAD + CHEVRON_BACK, PAD + CHEVRON_BACK)
	var scale := minf(half.x / maxf(absf(dir.x), 0.001), half.y / maxf(absf(dir.y), 0.001))
	var tip := centre + dir * scale
	var side := dir.orthogonal() * CHEVRON_HALF_WIDTH
	var points := PackedVector2Array([tip + dir * CHEVRON_TIP, tip - dir * CHEVRON_BACK + side, tip - dir * CHEVRON_BACK - side])
	_marks.draw_colored_polygon(points, Color(color, 1.0))


## Back to not lost, as the path indicator's reset.
func _reset_lost() -> void:
	_lost = false
	_from = -1
	_goal = {}
	_crash_at = -1.0
	_off_for = 0.0


## The path indicator's rule for being lost, for the followed car `me`, `dt`
## seconds after the last frame.
func _track_lost(me: Dictionary, t: float, dt: float) -> void:
	var path: Array = _frame["path"]
	var piece: int = me["piece"]
	if piece < 0 or piece >= path.size() or me["crash"] == 3:
		_reset_lost()
		return
	if not is_same(path, _cover_path):
		_cover_path = path
		_cover = _count_cover(path)
	var goal := {}
	for key in ["next", "fork"]:
		var n := int(path[piece][key])
		if n < 0:
			continue
		goal[n] = true
		if _crossing(path, n) and int(path[n]["next"]) >= 0:
			goal[int(path[n]["next"])] = true  # the piece past a crossing
	if me["respawned"] != _respawned:  # a respawn ends being lost
		_respawned = me["respawned"]
		_reset_lost()
	var body: Vector3 = me["body"]
	var here := Vector2i(floori(body.x) >> 10, floori(body.z) >> 10)
	var on_path: bool = (path[piece]["tiles"] as Rect2i).has_point(here)
	for n: int in goal:
		on_path = on_path or (path[n]["tiles"] as Rect2i).has_point(here)
	var crashed: bool = me["crash"] == 1 or me["crash"] == 2
	if not crashed:
		_crash_at = -1.0
	elif _crash_at < 0.0:
		_crash_at = t
	_flying = not me["on_ground"]
	if not _flying:
		_off_for = _off_for + dt if not crashed and not on_path else 0.0
	var wrong: bool = me["going_back"] or me["arrow"] == 3
	if _lost and piece != _from:
		if _goal.has(piece) and not crashed and not wrong:
			_lost = false
		else:
			_from = piece
			_goal = goal
	if wrong or _off_for >= OFF_GRACE or (crashed and t - _crash_at >= CRASH_DELAY):
		if not _lost:
			_from = piece
			_goal = goal
		_lost = true


## Tile -> the number of path pieces on it: roads cross or meet where it is 2+.
static func _count_cover(path: Array) -> Dictionary:
	var cover := {}
	for e: Dictionary in path:
		var r: Rect2i = e["tiles"]
		for y in range(r.position.y, r.end.y):
			for x in range(r.position.x, r.end.x):
				cover[y * 64 + x] = cover.get(y * 64 + x, 0) + 1
	return cover


func _crossing(path: Array, n: int) -> bool:
	var r: Rect2i = path[n]["tiles"]
	for y in range(r.position.y, r.end.y):
		for x in range(r.position.x, r.end.x):
			if _cover.get(y * 64 + x, 0) > 1:
				return true
	return false


## Original units (x east, Z north) to tile units (y south).
static func _tile_pos(body: Vector3) -> Vector2:
	return Vector2(body.x / 1024.0, TILES - body.z / 1024.0)


## The car's facing on the map: heading 0 is north, a quarter turn is east.
static func _forward(car: Dictionary) -> Vector2:
	var h: float = car["heading"]
	return Vector2(sin(h), -cos(h))
