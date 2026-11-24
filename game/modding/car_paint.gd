class_name CarPaint
extends RefCounted
## Car shape materials for plugins: parts, repaints, new colours past the
## original's list (docs/plugins/cars.md; shape chunks in docs/formats.md).

## The brake lights, drawn 0x2E, or 0x2F while braking (ShapeMesh.build).
const LIGHTS := 0x2D
## The first material past the original's list: the first new colour.
const FIRST_NEW := 129
## material -> {plugin id: true}; a colour goes with the last of its owners.
static var color_owners := {}
## Every part name; "all" is every primitive.
const PARTS := ["paint", "trim", "lights", "wheels", "lines", "spheres", "points", "all"]


## Read-only {index, type, flags, materials (one per paint job), part} per
## primitive of shape chunk `bytes`; [] for bytes that are no shape.
static func primitives(bytes: PackedByteArray) -> Array:
	var out := []
	for p in _walk(bytes):
		var prim := {"index": p[0], "type": p[1], "flags": p[2], "materials": bytes.slice(p[3], p[3] + p[4])}
		prim["part"] = part_of(prim["type"], prim["materials"])
		prim.make_read_only()
		out.append(prim)
	return out


## The part (PARTS) of a primitive of type `type` with `materials`.
static func part_of(type: int, materials: PackedByteArray) -> String:
	match type:
		StuntsShape.PRIM_WHEEL:
			return "wheels"
		StuntsShape.PRIM_LINE:
			return "lines"
		StuntsShape.PRIM_SPHERE:
			return "spheres"
		StuntsShape.PRIM_PARTICLE:
			return "points"
	if LIGHTS in materials:
		return "lights"
	for m in materials:
		if m != materials[0]:
			return "paint"
	return "trim"


## {bytes, changed}: each primitive's materials set to `fn(prim)`; a result of
## another size or type leaves that primitive as it was.
static func repaint(bytes: PackedByteArray, fn: Callable) -> Dictionary:
	var out := bytes.duplicate()
	var changed := 0
	var walk := _walk(bytes)
	var prims := primitives(bytes)
	for i in prims.size():
		var prim: Dictionary = prims[i]
		var mats: Variant = fn.call(prim)
		var old: PackedByteArray = prim["materials"]
		if not (mats is PackedByteArray) or (mats as PackedByteArray).size() != old.size() or mats == old:
			continue
		var at: int = walk[i][3]
		for p in old.size():
			out[at + p] = (mats as PackedByteArray)[p]
		changed += 1
	return {"bytes": out, "changed": changed}


## {bytes, changed}: materials of `map` (old -> new) changed on `part`'s
## primitives, in paint job `paint` (-1: every one).
static func recolor(bytes: PackedByteArray, map: Dictionary, part := "paint", paint := -1) -> Dictionary:
	return repaint(bytes, recolor_fn(map, part, paint))


## recolor's change as a repaint Callable (StuntsPlugin.repaint_car).
static func recolor_fn(map: Dictionary, part := "paint", paint := -1) -> Callable:
	return func(prim: Dictionary) -> PackedByteArray:
		var mats: PackedByteArray = (prim["materials"] as PackedByteArray).duplicate()
		if part == "all" or prim["part"] == part:
			for p in mats.size():
				if (paint < 0 or p == paint) and map.has(mats[p]):
					mats[p] = int(map[mats[p]])
		return mats


## A new material drawn in `color` (a colour added before keeps its material);
## -1 when full. `owner` defaults to PluginHost.acting.
static func add_color(color: Color, owner := "") -> int:
	return add_colors([color], owner)


## Consecutive new materials for `colors` (tyre, rim, hub): the first one's
## number, reused for the same run; -1 when they do not fit.
static func add_colors(colors: Array, owner := "") -> int:
	if colors.is_empty():
		return -1
	var have: Dictionary = ShapeMesh.plugin_colors
	for start in range(FIRST_NEW, 256 - colors.size() + 1):
		var same := true
		for k in colors.size():
			same = same and have.get(start + k) == colors[k]
		if same:
			_own(start, colors.size(), owner)
			return start
	var next := -1
	for start in range(FIRST_NEW, 256 - colors.size() + 1):
		var free := true
		for k in colors.size():
			free = free and not have.has(start + k)
		if free:
			next = start
			break
	if next < 0:
		push_warning("CarPaint: no room for %d more colours (materials %d-255 taken)." % [colors.size(), FIRST_NEW])
		return -1
	for k in colors.size():
		have[next + k] = colors[k]
	_own(next, colors.size(), owner)
	return next


static func _own(start: int, count: int, owner: String) -> void:
	owner = PluginHost.owner_or(owner)
	for m in range(start, start + count):
		var by: Dictionary = color_owners.get(m, {})
		by[owner] = true
		color_owners[m] = by


## `owner`'s new colours freed, except those another plugin added too.
static func remove_owner(owner: String) -> void:
	for m: int in color_owners.keys():
		var by: Dictionary = color_owners[m]
		if not by.has(owner):
			continue
		by.erase(owner)
		if by.is_empty():
			color_owners.erase(m)
			ShapeMesh.plugin_colors.erase(m)


## [index, type, flags, materials' offset, paint jobs] per primitive; [] if bad.
static func _walk(bytes: PackedByteArray) -> Array:
	var out := []
	if bytes.size() < 4:
		return out
	var verts := bytes[0]
	var prims := bytes[1]
	var paints := bytes[2]
	var at := 4 + verts * 6 + prims * 8
	for i in prims:
		if at + 2 + paints > bytes.size():
			return []
		var type := bytes[at]
		out.append([i, type, bytes[at + 1], at + 2, paints])
		at += 2 + paints + StuntsShape.vertex_count(type)
	return out
