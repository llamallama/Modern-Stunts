extends StuntsPlugin
## Shadows plugin: hard sun shadows from shadow maps of its own, drawn into the
## race through the drawings' shading stage (docs/plugins/views.md).

var _stage: GDScript
var _shadow_map: GDScript
var _rig_script: GDScript
var _casters_script: GDScript
var _track_map_script: GDScript
var _menu_script: GDScript
## The car menu's shadows (menu_shadow.gd), and that menu's plugin root.
var _menu: RefCounted
var _menu_root: Node
## The race's track triangles (track_casters.gd), built for seat 0's view,
## and its map of the standing track (track_map.gd); null without scenery.
var _casters: RefCounted
var _track_map: RefCounted
## The frame's track_changes when the signs were last read.
var _track_changes := 0
## Whether this plugin holds the shading stage, and has every global the
## stage declares.
var _staged := false
var _globals_added := false
## Per seat: the rig of that race view, and the view's plugin root.
var _rigs: Array = [null, null]
var _roots: Array = [null, null]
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
	_casters_script = files.load_script("track_casters.gd")
	_track_map_script = files.load_script("track_map.gd")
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
			if not _rigs[seat].placed:
				_drop_rig(seat)
				_roots[seat] = frame["root"]  # refused once: not again in this view
	if _rigs[seat] == null:
		return
	if seat == 0 and not _match_scenery(frame):
		_drop_rig(seat)
		_roots[seat] = frame["root"]
		return
	if seat == 0:
		views.set_shader_global(_stage.POSE, float(frame["animated_paint"]))
	if seat == 0 and _casters != null and frame["track_changes"] != _track_changes:
		_track_changes = frame["track_changes"]
		_casters.update_signs(frame["signs_standing"])
		_track_map.draw(_casters.standing)
	_rigs[seat].update(frame)


## Builds or drops the track's casters as the scenery option says; false
## when the view refused the track map.
func _match_scenery(frame: Dictionary) -> bool:
	var scenery: bool = settings.value("scenery")
	if scenery == (_casters != null):
		return true
	if scenery:
		return _build_casters(frame)
	_drop_casters()
	return true


## Frees the track map and zeroes its size, so track_shadow finds nothing.
func _drop_casters() -> void:
	if _track_map != null:
		_track_map.free_map()
	_track_map = null
	_casters = null
	views.set_shader_global(_stage.TRACK_MAP_SIZE, Vector2.ZERO)


## The track's triangles for this race, handed to the stage's globals; false
## when the view refused the track map, and the caller then drops them.
func _build_casters(frame: Dictionary) -> bool:
	_casters = _casters_script.new(frame["track_drawings"], frame["signs_standing"], _stage.sun_axes(), _stage.ROW)
	_track_changes = frame["track_changes"]
	var values := {
		_stage.TRIANGLES: _casters.triangles, _stage.CELLS: _casters.cells,
		_stage.REFS: _casters.refs, _stage.SIGNS: _casters.signs,
		_stage.GRID: _casters.grid, _stage.GRID_SIZE: _casters.grid_size,
	}
	_track_map = _track_map_script.new(_casters, views, frame, _stage)
	if not _track_map.placed:
		return false
	_track_map.draw(_casters.standing)
	values[_stage.TRACK_MAP] = _track_map.texture
	values[_stage.TRACK_MAP_PLACE] = _track_map.place
	values[_stage.TRACK_MAP_SIZE] = _track_map.size
	for global: String in values:
		views.set_shader_global(global, values[global])
	return true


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
	if seat == 0:
		_drop_casters()


## The stage's code changes with the scenery option; the casters follow in
## the next picture (_match_scenery).
func _setting_changed(key: String, _value: Variant) -> void:
	if key == "scenery" and _staged:
		_take_stage()


func _take_stage() -> void:
	if not _globals_added:
		return
	_staged = views.set_shading({"code": _stage.code(settings.value("scenery")), "ground": true, "material": true})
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
	_palette.set_image(colours)
	var labs := Image.create(palette.size(), 1, false, Image.FORMAT_RGBAF)
	for i in shades.size():
		labs.set_pixel(i, 0, Color(shades[i].x, shades[i].y, shades[i].z))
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
	for sampler in [_stage.TABLE, _stage.PALETTE, _stage.TRIANGLES, _stage.CELLS, _stage.REFS, _stage.SIGNS, _stage.TRACK_MAP]:
		out.append([sampler, RenderingServer.GLOBAL_VAR_TYPE_SAMPLER2D, null])
	out.append([_stage.TRACK_MAP_PLACE, RenderingServer.GLOBAL_VAR_TYPE_VEC4, Vector4.ZERO])
	out.append([_stage.TRACK_MAP_SIZE, RenderingServer.GLOBAL_VAR_TYPE_VEC2, Vector2.ZERO])
	out.append([_stage.GRID, RenderingServer.GLOBAL_VAR_TYPE_VEC4, Vector4.ZERO])
	out.append([_stage.GRID_SIZE, RenderingServer.GLOBAL_VAR_TYPE_VEC2, Vector2.ZERO])
	out.append([_stage.POSE, RenderingServer.GLOBAL_VAR_TYPE_FLOAT, 0.0])
	for seat: int in _stage.VIEWS:
		out.append([_stage.depth_name(seat), RenderingServer.GLOBAL_VAR_TYPE_VEC2, Vector2(0.0, 1.0)])
		for map: String in _stage.map_names(seat):
			out.append([map, RenderingServer.GLOBAL_VAR_TYPE_SAMPLER2D, null])
			out.append([map + "_from", RenderingServer.GLOBAL_VAR_TYPE_MAT4, Projection.IDENTITY])
			out.append([map + "_texel", RenderingServer.GLOBAL_VAR_TYPE_VEC2, Vector2.ZERO])
	return out
