class_name CarPaint
extends RefCounted
## A car shape's colours for plugins (not in the original): what StuntsPlugin.repaint_car and
## recolor_car use on a car's ST<id> shape chunks (car0-car2), and new colours for the cars' drawing.
## Nothing here reaches the simulation, and a game with no plugin using it draws as before.
## No flags or env vars.
##
## A shape chunk (docs/formats.md): a header (vertices, primitives, paint jobs, 0), the vertices (three
## s16 each), two culling tables (4 bytes per primitive), then each primitive: type, flags, one
## material byte per paint job (the car menu's paints), its vertex indices (StuntsShape.vertex_count).
## A material is an index into the original's material colour list (MaterialColors.PALETTE_INDEX:
## 129 entries, each a palette index); the race and the menus draw a car through ShapeMesh, which looks
## the material's colour up there. Parts (part_of), by what the original's car shapes hold:
##   paint   a polygon whose material differs between paint jobs: the body colour
##   trim    any other polygon (glass, grille, bumpers, the underside)
##   lights  a polygon of material 0x2D: the brake lights, which the race draws as 0x2E, or 0x2F while
##           braking (so a light given another material no longer lights up)
##   wheels  a wheel (type 12): material m is the tyre, m + 1 the rim and m + 2 the hub
##   lines, spheres, points (types 2, 11 and 1)
## New colours (add_color, add_colors): the VGA palette is the game's own 256 entries, every one in
## use by the pictures, so it takes no colour of a plugin; instead a material past the original's
## list (FIRST_NEW to 255) gets a colour of its own, which ShapeMesh draws in full colour (the race's
## cars, the car menus' car, the title's shapes). So a car has at most 127 new colours in all (fewer
## when other plugins took some), and they reach only the cars' 3D drawing: the track (TrackMesh), the
## 2D pictures and a shape drawn by a plugin's own renderer that reads the palette never show them.

## Material 0x2D: the brake lights (ShapeMesh.build).
const LIGHTS := 0x2D
## The first material past the original's list: the first new colour.
const FIRST_NEW := 129
## The plugins of each new colour (add_colors; PluginHost.acting): material -> {plugin id: true}; a
## colour goes when the last of them is switched off (remove_owner).
static var color_owners := {}
## Every part name; "all" is every primitive.
const PARTS := ["paint", "trim", "lights", "wheels", "lines", "spheres", "points", "all"]


## The primitives of shape chunk `bytes`: one read-only Dictionary each, in order: index, type, flags,
## materials (PackedByteArray, one per paint job), part (part_of); [] for bytes that are no shape.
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


## Shape chunk `bytes` with each primitive's materials what `fn(prim) -> PackedByteArray` returns for
## it (prim as primitives gives it; one material per paint job, the same size, else left as it was):
## {bytes, changed (primitives whose materials changed)}.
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


## Shape chunk `bytes` with the materials of `map` (old material -> new) changed on the primitives of
## `part` (PARTS), in paint job `paint` (-1: every one): {bytes, changed}.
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


## A new material drawn in `color` (the same material for a colour added before), -1 with a warning
## when the 127 are taken. `owner` is the plugin it is of (default the one whose code runs,
## PluginHost.acting): switched off, the colour goes (remove_owner).
static func add_color(color: Color, owner := "") -> int:
	return add_colors([color], owner)


## New materials for `colors` one after another (a wheel's tyre, rim and hub), the first one's
## number; the same for colours added before in that order; -1 with a warning when they do not fit.
## `owner` as for add_color.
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
	var next := FIRST_NEW
	for m: int in have:
		next = maxi(next, m + 1)
	if next + colors.size() > 256:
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


## Plugin `owner`'s new colours given up (switched off, PluginHost.switch): each that no other plugin
## added too gone from ShapeMesh.plugin_colors, its material free again.
static func remove_owner(owner: String) -> void:
	for m: int in color_owners.keys():
		var by: Dictionary = color_owners[m]
		if not by.has(owner):
			continue
		by.erase(owner)
		if by.is_empty():
			color_owners.erase(m)
			ShapeMesh.plugin_colors.erase(m)


## [index, type, flags, materials' offset, paint jobs] per primitive of `bytes`; [] for no shape.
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
