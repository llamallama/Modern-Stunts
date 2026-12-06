extends StuntsPlugin
## Baked shadows plugin: the track's sun shadows worked out once per track as
## decals, and the moving things' through shadow maps; for weak GPUs.

## The bake's cache files change with it: raise this when bake.gd changes.
const BAKE_VERSION := 6
## A cache file that unpacks past this many bytes is taken as damaged, and
## the track bakes again.
const MAX_CACHE_BYTES := 1 << 28

var _stage: GDScript
var _shadow_map: GDScript
var _rig_script: GDScript
var _bake_script: GDScript
var _near_script: GDScript
var _menu_script: GDScript
## The car menu's shadows (menu_shadow.gd), and that menu's plugin root.
var _menu: RefCounted
var _menu_root: Node
## The race's bake (bake.gd), the track_drawings it was made from, and the
## track casters near the cars (near_casters.gd).
var _bake: RefCounted
var _baked_from: Array = []
var _near: RefCounted
## Whether this plugin holds the shading stage, and has every global the
## stage declares.
var _staged := false
var _globals_added := false
## Per seat: the rig of that race view, the view's plugin root, whether it
## holds the decal sets, and the frame's track_changes and animated_paint
## when they were shown.
var _rigs: Array = [null, null]
var _roots: Array = [null, null]
var _has_decals: Array = [false, false]
var _track_changes: Array = [-1, -1]
var _paints: Array = [-1, -1]
var _table := ImageTexture.new()
var _palette := ImageTexture.new()
## The palette in CIELAB, for the car menu's turntable (menu_shadow.gd).
var _palette_lab := ImageTexture.new()
## ShapeMesh.plugin_colors when the table was built; null before.
var _table_extras: Variant = null


func _plugin_loaded() -> void:
	_stage = files.load_script("stage.gd")
	_shadow_map = files.load_script("shadow_map.gd")
	_rig_script = files.load_script("shadow_rig.gd")
	_bake_script = files.load_script("bake.gd")
	_near_script = files.load_script("near_casters.gd")
	_menu_script = files.load_script("menu_shadow.gd")
	_globals_added = _add_globals()
	if not _globals_added:
		log_warning("a shader global was refused: no shadows")
	_take_stage()


func _race_frame(frame: Dictionary) -> void:
	_draw(frame)


func _seat_frame(frame: Dictionary) -> void:
	_draw(frame)


func _draw(frame: Dictionary) -> void:
	var seat: int = frame["seat"]
	if not is_instance_valid(_roots[seat]) or frame["root"] != _roots[seat]:
		_drop_rig(seat)
		_roots[seat] = frame["root"]
		# another plugin may have let the stage go since
		if not _staged:
			_take_stage()
		if _staged:
			if _table_extras == null or ShapeMesh.plugin_colors != _table_extras:
				_build_table(frame["palette"])
			_rigs[seat] = _rig_script.new(_stage, _shadow_map, views, frame)
			_has_decals[seat] = false
			if not _rigs[seat].placed:
				_drop_rig(seat)
				_roots[seat] = frame["root"]  # refused once: not again in this view
	if _rigs[seat] == null:
		return
	if not _match_scenery(frame):
		_drop_rig(seat)
		_roots[seat] = frame["root"]
		return
	if _has_decals[seat]:
		_show_sets(frame)
		if seat == 0:
			_near.update(frame["cars"], frame["signs_standing"], frame["animated_paint"])
	_rigs[seat].update(frame)


## Adds or takes out the track's shadows on the view of `frame` as the
## scenery option says; false when the view refused them. A set the view
## refuses to take out is not this plugin's there, so the rig stays.
func _match_scenery(frame: Dictionary) -> bool:
	var seat: int = frame["seat"]
	var scenery: bool = settings.value("scenery")
	if scenery == _has_decals[seat]:
		return true
	if scenery:
		_has_decals[seat] = _add_decals(frame)
		return _has_decals[seat]
	if not _remove_sets(frame, _bake.sets.keys()):
		log_warning("the view refused to take out a decal set")
	_has_decals[seat] = false
	return true


## Takes decal sets `set_ids` out of the view of `frame`; false when the
## view refused one of them.
func _remove_sets(frame: Dictionary, set_ids: Array) -> bool:
	var removed := true
	for set_id: String in set_ids:
		if not views.remove_track_decals(frame, set_id):
			removed = false
	return removed


## The track's shadows on the view of `frame`, baked first for a new track;
## false when the view refused them.
func _add_decals(frame: Dictionary) -> bool:
	var drawings: Array = frame["track_drawings"]
	if drawings != _baked_from:
		_bake = _load_bake(frame)
		_baked_from = drawings
		_near = _near_script.new(_stage, _shadow_map, views, _bake)
	var seat: int = frame["seat"]
	_track_changes[seat] = -1
	_paints[seat] = -1
	var added := []
	for set_id: String in _bake.sets:
		if not views.add_track_decals(frame, set_id, _bake.sets[set_id]):
			if not _remove_sets(frame, added):
				log_warning("refused decal sets were left in the view")
			return false
		added.append(set_id)
	return true


## The sign sets show while their sign stands, the pose sets in their pose.
func _show_sets(frame: Dictionary) -> void:
	var seat: int = frame["seat"]
	var standing: Array = frame["signs_standing"]
	if frame["track_changes"] != _track_changes[seat]:
		_track_changes[seat] = frame["track_changes"]
		for sign in standing.size():
			if _bake.sets.has(_bake_script.SIGN % sign):
				views.set_track_decals_shown(frame, _bake_script.SIGN % sign, standing[sign])
	if frame["animated_paint"] != _paints[seat]:
		_paints[seat] = frame["animated_paint"]
		for paint: int in TrackScenery.ANIMATED_PAINT:
			if _bake.sets.has(_bake_script.POSE % paint):
				views.set_track_decals_shown(frame, _bake_script.POSE % paint, paint == _paints[seat])


## The bake for the frame's track: from this plugin's data folder when this
## track was baked before, else made now and kept there.
func _load_bake(frame: Dictionary) -> RefCounted:
	var name := "bake_%s.bin" % _bake_key(frame)
	if files.has(name, FilesApi.DATA):
		var data: Variant = _read_cache(files.read_bytes(name, FilesApi.DATA))
		if data is Dictionary:
			return _bake_script.from_data(_bake_script, data)
		log_warning("unreadable cache %s: baking again" % name)
	var start := Time.get_ticks_usec()
	var shades := PackedVector3Array()
	for p: Color in frame["palette"]:
		shades.append(_stage.lab(Vector3(p.r, p.g, p.b)))
	var colours := {}
	var shade := func(material: int) -> Color:
		if not colours.has(material):
			colours[material] = _shadow_colour(material, frame["palette"], shades)
		return colours[material]
	var bake: RefCounted = _bake_script.new(frame["track_drawings"], _stage.sun_axes(), shade)
	log_info("baked %d casters in %d ms" % [bake.slots.size(), (Time.get_ticks_usec() - start) / 1000])
	var raw := var_to_bytes(bake.to_data())
	files.write_bytes(name, var_to_bytes([raw.size(), raw.compress(FileAccess.COMPRESSION_ZSTD)]))
	return bake


## A cache file's bake data, or null for a damaged one: its size, then its
## bytes packed, since Godot unpacks zstd only to a known size.
static func _read_cache(file: PackedByteArray) -> Variant:
	var stored: Variant = bytes_to_var(file)
	if not (stored is Array and stored.size() == 2 and stored[0] is int and stored[1] is PackedByteArray):
		return null
	if stored[0] <= 0 or stored[0] > MAX_CACHE_BYTES:
		return null
	return bytes_to_var((stored[1] as PackedByteArray).decompress(stored[0], FileAccess.COMPRESSION_ZSTD))


## What a bake depends on: its version, the sun and shade, the palette, and
## each drawing with its shape.
func _bake_key(frame: Dictionary) -> String:
	var hashing := HashingContext.new()
	hashing.start(HashingContext.HASH_SHA256)
	hashing.update(var_to_bytes([BAKE_VERSION, _stage.SUN_BEARING, _stage.SUN_HEIGHT, _stage.SHADE, frame["palette"]]))
	var shapes := {}
	for drawing: Dictionary in frame["track_drawings"]:
		hashing.update(var_to_bytes([drawing["shape_name"], drawing["paint"], drawing["transform"], drawing["sign"], drawing["animated"]]))
		var shape: StuntsShape = drawing["shape"]
		if shape != null and not shapes.has(drawing["shape_name"]):
			shapes[drawing["shape_name"]] = true
			hashing.update(var_to_bytes([shape.verts, shape.prims]))
	return hashing.finish().hex_encode()


## Material `material`'s shadow colour: the palette colour nearest (in
## CIELAB, `shades`) to its colour times stage.gd's SHADE.
func _shadow_colour(material: int, palette: PackedColorArray, shades: PackedVector3Array) -> Color:
	var index: int = MaterialColors.PALETTE_INDEX[material] if material < MaterialColors.PALETTE_INDEX.size() else material
	var colour := palette[index & 0xFF]
	var target: Vector3 = _stage.lab(Vector3(colour.r, colour.g, colour.b) * _stage.SHADE)
	var best := 0
	for i in shades.size():
		if shades[i].distance_squared_to(target) < shades[best].distance_squared_to(target):
			best = i
	return palette[best]


func _car_menu_frame(frame: Dictionary) -> void:
	if not _staged:
		return
	if not is_instance_valid(_menu_root) or frame["root"] != _menu_root:
		if _menu != null:
			_menu.free_nodes()
		if _table_extras == null or ShapeMesh.plugin_colors != _table_extras:
			_build_table(frame["palette"])
		_menu_root = frame["root"]
		_menu = _menu_script.new(_stage, _shadow_map, views, frame, _palette, _palette_lab)
		if not _menu.placed:
			_menu.free_nodes()
			_menu = null
	if _menu != null:
		_menu.update(frame)


func _drop_rig(seat: int) -> void:
	if _rigs[seat] != null:
		_rigs[seat].free_maps()
	_rigs[seat] = null
	_roots[seat] = null


## The stage's code changes with the scenery option; the decals follow in
## the next picture (_match_scenery).
func _setting_changed(key: String, _value: Variant) -> void:
	if key == "scenery" and _staged:
		_take_stage()


func _take_stage() -> void:
	if not _globals_added:
		return
	_staged = views.set_shading({"code": _stage.code(settings.value("scenery")), "ground": true})
	if not _staged:
		log_warning("another plugin shades the drawings: no shadows")


## For each light level, each drawn colour's cell (by its 6-bit RGB) holds the
## index of the palette colour nearest (in CIELAB) to it times that level's
## factor; 64 slices of 64x64 by blue, eight to a row, a 512x512 block a level.
func _build_table(palette: PackedColorArray) -> void:
	var levels: int = _stage.LEVELS
	var image := Image.create(512, 512 * levels, false, Image.FORMAT_R8)
	var shades := PackedVector3Array()
	for p in palette:
		shades.append(_stage.lab(Vector3(p.r, p.g, p.b)))
	var done := {}
	for colour: Color in Array(palette) + ShapeMesh.plugin_colors.values():
		var cell := Vector2i(roundi(colour.r * 63.0) + 64 * (roundi(colour.b * 63.0) % 8), roundi(colour.g * 63.0) + 64 * (roundi(colour.b * 63.0) / 8))
		if done.has(cell):
			continue
		done[cell] = true
		for level in levels:
			var factor: float = lerpf(_stage.SHADE, 1.0, float(level) / (levels - 1))
			var target: Vector3 = _stage.lab(Vector3(colour.r, colour.g, colour.b) * factor)
			var best := 0
			var best_distance := shades[0].distance_squared_to(target)
			for i in shades.size():
				var distance := shades[i].distance_squared_to(target)
				if distance < best_distance:
					best = i
					best_distance = distance
			image.set_pixel(cell.x, cell.y + 512 * level, Color(best / 255.0, 0.0, 0.0))
	_table.set_image(image)
	var colours := Image.create(palette.size(), 1, false, Image.FORMAT_RGBAF)
	for i in palette.size():
		colours.set_pixel(i, 0, palette[i])
	colours.convert(Image.FORMAT_RGBAH)
	_palette.set_image(colours)
	var labs := Image.create(palette.size(), 1, false, Image.FORMAT_RGBAF)
	for i in shades.size():
		labs.set_pixel(i, 0, Color(shades[i].x, shades[i].y, shades[i].z))
	labs.convert(Image.FORMAT_RGBAH)
	_palette_lab.set_image(labs)
	_table_extras = ShapeMesh.plugin_colors.duplicate()


## False when the views refused one of the globals.
func _add_globals() -> bool:
	var empty := ImageTexture.create_from_image(Image.create(1, 1, false, Image.FORMAT_RGBA8))
	var added := true
	for global in _globals():
		var value: Variant = global[2]
		if global[0] == _stage.TABLE:
			value = _table
		elif global[0] == _stage.PALETTE:
			value = _palette
		elif global[1] == RenderingServer.GLOBAL_VAR_TYPE_SAMPLER2D:
			value = empty
		if not views.add_shader_global(global[0], global[1], value):
			added = false
	return added


## [name, type, value] of every global uniform the stage declares.
func _globals() -> Array:
	var out := []
	for sampler in [_stage.TABLE, _stage.PALETTE]:
		out.append([sampler, RenderingServer.GLOBAL_VAR_TYPE_SAMPLER2D, null])
	for car: int in _stage.CARS:
		var near: String = _stage.near_name(car)
		out.append([near, RenderingServer.GLOBAL_VAR_TYPE_SAMPLER2D, null])
		out.append([near + "_box", RenderingServer.GLOBAL_VAR_TYPE_VEC4, Vector4.ZERO])
		out.append([near + "_depth", RenderingServer.GLOBAL_VAR_TYPE_VEC2, Vector2.ZERO])
	for seat: int in _stage.VIEWS:
		out.append([_stage.depth_name(seat), RenderingServer.GLOBAL_VAR_TYPE_VEC2, Vector2(0.0, 1.0)])
		for map: String in _stage.map_names(seat):
			out.append([map, RenderingServer.GLOBAL_VAR_TYPE_SAMPLER2D, null])
			out.append([map + "_from", RenderingServer.GLOBAL_VAR_TYPE_MAT4, Projection.IDENTITY])
			out.append([map + "_texel", RenderingServer.GLOBAL_VAR_TYPE_VEC2, Vector2.ZERO])
	return out
