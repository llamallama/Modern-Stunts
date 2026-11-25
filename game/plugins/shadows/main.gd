extends StuntsPlugin
## Shadows plugin: hard sun shadows from shadow maps of its own, drawn into the
## race through the drawings' shading stage (docs/plugins/views.md).

var _stage: GDScript
var _shadow_map: GDScript
var _rig_script: GDScript
## Whether this plugin holds the shading stage.
var _staged := false
## Per seat: the rig of that race view, and the view's plugin root.
var _rigs: Array = [null, null]
var _roots: Array = [null, null]
## Read at the first race, when the game folder is known.
var _palette := PackedColorArray()
var _table := ImageTexture.new()
## ShapeMesh.plugin_colors when the table was built; null before.
var _table_extras: Variant = null


func _plugin_loaded() -> void:
	_stage = load(path("stage.gd"))
	_shadow_map = load(path("shadow_map.gd"))
	_rig_script = load(path("shadow_rig.gd"))
	_add_globals()
	_staged = set_shading({"code": _stage.code(_rig_script.MAX_CASCADES), "ground": true})
	if not _staged:
		log_warning("another plugin shades the drawings: no shadows")


func _plugin_unloading() -> void:
	for seat in _rigs.size():
		_drop_rig(seat)
	remove_shading()
	for global in _globals():
		RenderingServer.global_shader_parameter_remove(global[0])


func _race_frame(frame: Dictionary) -> void:
	_draw(frame)


func _seat_frame(frame: Dictionary) -> void:
	_draw(frame)


func _draw(frame: Dictionary) -> void:
	if not _staged:
		return
	var seat: int = frame["seat"]
	if not is_instance_valid(_roots[seat]) or frame["root"] != _roots[seat]:
		_drop_rig(seat)
		if not _palette_ready():
			return
		_roots[seat] = frame["root"]
		_rigs[seat] = _rig_script.new(_stage, _shadow_map, frame)
	_rigs[seat].update(frame)


func _drop_rig(seat: int) -> void:
	if _rigs[seat] != null:
		_rigs[seat].free_maps()
	_rigs[seat] = null
	_roots[seat] = null


## The shadow colour table for the palette and the plugins' paints now; false,
## with the stage taken out, when the game files have no palette.
func _palette_ready() -> bool:
	if _palette.is_empty():
		_palette = _read_palette()
		if _palette.is_empty():
			log_error("SDMAIN.PVS has no palette (chunk !pal): no shadows")
			remove_shading()
			_staged = false
			return false
	if _table_extras == null or ShapeMesh.plugin_colors != _table_extras:
		_build_table()
	return true


## 256 colours of 6-bit VGA levels after a 16-byte header.
func _read_palette() -> PackedColorArray:
	var res := game_res("SDMAIN.PVS")
	if res == null or not res.chunks.has("!pal") or (res.chunks["!pal"] as PackedByteArray).size() < 16 + 768:
		return PackedColorArray()
	var bytes: PackedByteArray = res.chunks["!pal"]
	var out := PackedColorArray()
	for i in 256:
		var at := 16 + i * 3
		out.append(Color(bytes[at] / 63.0, bytes[at + 1] / 63.0, bytes[at + 2] / 63.0))
	return out


## Each drawn colour's cell, by its 6-bit RGB, holds the palette colour nearest
## to it times SHADE; 64 slices of 64x64 by blue, eight to a row.
func _build_table() -> void:
	var image := Image.create(512, 512, false, Image.FORMAT_RGBAF)
	var colours := Array(_palette) + ShapeMesh.plugin_colors.values()
	for colour: Color in colours:
		var target: Color = colour * float(_stage.SHADE)
		var best := _palette[0]
		for p in _palette:
			if _distance(p, target) < _distance(best, target):
				best = p
		var r := roundi(colour.r * 63.0)
		var g := roundi(colour.g * 63.0)
		var b := roundi(colour.b * 63.0)
		image.set_pixel(r + 64 * (b % 8), g + 64 * (b / 8), Color(best.r, best.g, best.b, 1.0))
	_table.set_image(image)
	_table_extras = ShapeMesh.plugin_colors.duplicate()


static func _distance(a: Color, b: Color) -> float:
	return Vector3(a.r - b.r, a.g - b.g, a.b - b.b).length_squared()


func _add_globals() -> void:
	var empty := ImageTexture.create_from_image(Image.create(1, 1, false, Image.FORMAT_RGBA8))
	for global in _globals():
		var value: Variant = global[2]
		if global[0] == _stage.TABLE:
			value = _table
		elif global[1] == RenderingServer.GLOBAL_VAR_TYPE_SAMPLER2D:
			value = empty
		RenderingServer.global_shader_parameter_add(global[0], global[1], value)


## [name, type, value] of every global uniform the stage declares.
func _globals() -> Array:
	var out := [[_stage.TABLE, RenderingServer.GLOBAL_VAR_TYPE_SAMPLER2D, null]]
	for seat in _stage.SEATS:
		out.append([_stage.depth_name(seat), RenderingServer.GLOBAL_VAR_TYPE_VEC2, Vector2(0.0, 1.0)])
		for map: String in _stage.map_names(seat, _rig_script.MAX_CASCADES):
			out.append([map, RenderingServer.GLOBAL_VAR_TYPE_SAMPLER2D, null])
			out.append([map + "_from", RenderingServer.GLOBAL_VAR_TYPE_MAT4, Projection.IDENTITY])
			out.append([map + "_texel", RenderingServer.GLOBAL_VAR_TYPE_VEC2, Vector2.ZERO])
	return out
