extends RefCounted
## The track's path as drawn lines, in tile units with x east and y south
## (y = 30 - Z / 1024). Built once per race from the frame's path.

## Design choice: the Bezier handle as a share of the piece's extent.
const HANDLE := 0.55
## The track's size in tiles; map_view.gd keeps the same value.
const TILES := 30
const SAMPLES := 8


## {"pieces": [{rect, curves, dashes}], "start": PackedVector2Array}.
static func build(path: Array) -> Dictionary:
	var rects: Array[Rect2] = []
	for e in path:
		var t: Rect2i = e["tiles"]
		rects.append(Rect2(t.position.x, TILES - t.end.y, t.size.x, t.size.y))
	var preds := []
	for i in path.size():
		preds.append([])
	for i in path.size():
		for link in [path[i]["next"], path[i]["fork"]]:
			if link >= 0 and link < path.size():
				preds[link].append(i)
	var pieces := []
	var start := PackedVector2Array()
	for i in path.size():
		var rect := rects[i]
		var centre := rect.get_center()
		var curves: Array[PackedVector2Array] = []
		var dashes: Array[PackedVector2Array] = []
		var entry = null
		for p in preds[i]:
			var g = _gate(rect, rects[p])
			if g != null:
				entry = {"p": g["p"], "n": -g["n"]}
				break
		var exits := []
		for link in [path[i]["next"], path[i]["fork"]]:
			if link < 0 or link >= path.size():
				continue
			var g = _gate(rect, rects[link])
			if g == null:
				dashes.append(PackedVector2Array([centre, rects[link].get_center()]))
			else:
				exits.append(g)
		if exits.is_empty() and entry == null:
			exits.append({"p": centre + Vector2(rect.size.x / 2, 0), "n": Vector2.RIGHT})
		if entry == null:
			# an entry's n points into the piece, an exit's out of it
			var e0: Dictionary = exits[0]
			entry = {"p": 2 * centre - e0["p"], "n": e0["n"]}
		for g in exits:
			curves.append(_curve(rect, entry, g))
		if exits.is_empty():
			var back: Dictionary = {"p": 2 * centre - entry["p"], "n": entry["n"]}
			curves.append(_curve(rect, entry, back))
		if i == 0:
			var perp: Vector2 = (entry["n"] as Vector2).orthogonal()
			var half := minf(rect.size.x, rect.size.y) / 2
			start = PackedVector2Array([entry["p"] + perp * half, entry["p"] - perp * half])
		pieces.append({"rect": rect, "curves": curves, "dashes": dashes})
	return {"pieces": pieces, "start": start}


## The edge `a` shares with `b`: {p: the overlap's midpoint, n: the unit vector
## from a to b}, or null when they only meet at a corner or not at all.
static func _gate(a: Rect2, b: Rect2) -> Variant:
	var lo := maxf(a.position.y, b.position.y)
	var hi := minf(a.end.y, b.end.y)
	if hi > lo + 0.01:
		if is_equal_approx(a.end.x, b.position.x):
			return {"p": Vector2(a.end.x, (lo + hi) / 2), "n": Vector2.RIGHT}
		if is_equal_approx(b.end.x, a.position.x):
			return {"p": Vector2(a.position.x, (lo + hi) / 2), "n": Vector2.LEFT}
	lo = maxf(a.position.x, b.position.x)
	hi = minf(a.end.x, b.end.x)
	if hi > lo + 0.01:
		if is_equal_approx(a.end.y, b.position.y):
			return {"p": Vector2((lo + hi) / 2, a.end.y), "n": Vector2.DOWN}
		if is_equal_approx(b.end.y, a.position.y):
			return {"p": Vector2((lo + hi) / 2, a.position.y), "n": Vector2.UP}
	return null


static func _curve(rect: Rect2, entry: Dictionary, exit: Dictionary) -> PackedVector2Array:
	var n_in: Vector2 = entry["n"]
	var n_out: Vector2 = exit["n"]
	var p0: Vector2 = entry["p"]
	var p3: Vector2 = exit["p"]
	var p1 := p0 + n_in * HANDLE * _extent(rect, n_in)
	var p2 := p3 - n_out * HANDLE * _extent(rect, n_out)
	var out := PackedVector2Array()
	for k in SAMPLES + 1:
		out.append(p0.bezier_interpolate(p1, p2, p3, float(k) / SAMPLES))
	return out


static func _extent(rect: Rect2, n: Vector2) -> float:
	return rect.size.x if absf(n.x) > 0.5 else rect.size.y
