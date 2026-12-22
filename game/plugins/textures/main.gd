extends StuntsPlugin
## Textures plugin: textures on the track's faces and the ground, and a
## gradient in the sky, each an option, through the track surface step
## (views.set_track_surface).

## The options, one for each texture, and the sky's.
const TEXTURES := ["road", "dirt", "ice", "grass", "water"]
const SKY := "sky"
## The option of the lines along the roads, and their decal set's id.
const LINES := "lines"

var _surface: GDScript
## How each texture draws (surface.gd's looks), empty until the step can draw.
var _looks := {}
var _warned := false
## Per seat, the pixel angle its shader global holds.
var _angles := {}
## The track_drawings that the lake globals were set from.
var _drawings := []
var _lines_script: GDScript
## The track's lines (road_lines.gd), and the track_drawings they are for.
var _lines: RefCounted
var _lined := []
## Per seat, the plugin root of the view whose lines are up to date, and
## whether that view has them.
var _line_roots := {}
var _has_lines := {}


func _plugin_loaded() -> void:
	_surface = files.load_script("surface.gd")
	_lines_script = files.load_script("road_lines.gd")
	if _surface == null or _lines_script == null:
		fail("a script did not load")
		return
	var pictures := {}
	for layer: int in _surface.PICTURES:
		pictures[layer] = files.load_image(_surface.PICTURES[layer])
		if pictures[layer] == null:
			log_warning("a picture did not load: no textures")
			return
	var layers: Array[Image] = _surface.layer_images(pictures)
	if not _add_globals(layers):
		log_warning("a shader global was refused: no textures")
		return
	_looks = _surface.looks(layers)
	_take_surface()


func _setting_changed(_key: String, _value: Variant) -> void:
	_take_surface()


## Draws the textures that are on, and lets the track go with none.
func _take_surface() -> void:
	if _looks.is_empty():
		return
	var on := {}
	for key: String in TEXTURES:
		on[key] = settings.value(key)
	var surface := {}
	if on.values().has(true) or settings.value(SKY):
		surface = {"code": _surface.code(_looks, on), "ground": on["grass"]}
		if settings.value(SKY):
			surface["sky"] = _surface.sky_code()
	if not views.set_track_surface(surface):
		log_warning("another plugin textures the track: no textures")


## False when the views refused one of the globals.
func _add_globals(layers: Array[Image]) -> bool:
	var texture := Texture2DArray.new()
	if texture.create_from_images(layers) != OK:
		return false
	if not views.add_shader_global(_surface.TEXTURE, RenderingServer.GLOBAL_VAR_TYPE_SAMPLER2DARRAY, texture):
		return false
	var random := ImageTexture.create_from_image(_surface.random_image())
	if not views.add_shader_global(_surface.RANDOM, RenderingServer.GLOBAL_VAR_TYPE_SAMPLER2D, random):
		return false
	for seat: int in _surface.SEATS:
		if not views.add_shader_global(_surface.pixel_name(seat), RenderingServer.GLOBAL_VAR_TYPE_FLOAT, _surface.START_PIXEL):
			return false
		_angles[seat] = _surface.START_PIXEL
	for id: String in [_surface.WATER_SHIFT, _surface.WATER_PHASE]:
		if not views.add_shader_global(id, RenderingServer.GLOBAL_VAR_TYPE_FLOAT, 0.0):
			return false
	for index: int in _surface.LAKE_GLOBALS:
		if not views.add_shader_global(_surface.lake_name(index), RenderingServer.GLOBAL_VAR_TYPE_IVEC4, Vector4i.ZERO):
			return false
	return true


func _race_frame(frame: Dictionary) -> void:
	_set_pixel(frame)
	_match_lines(frame)
	_set_lakes(frame["track_drawings"])
	if not _looks.is_empty():
		views.set_shader_global(_surface.WATER_SHIFT, _surface.water_shift(frame["time"]))
		views.set_shader_global(_surface.WATER_PHASE, _surface.water_phase(frame["time"]))


func _seat_frame(frame: Dictionary) -> void:
	_set_pixel(frame)
	_match_lines(frame)


## Adds or takes out the roads' lines on the view of `frame`, as their option
## says, made first for a new track.
func _match_lines(frame: Dictionary) -> void:
	var seat: int = frame["seat"]
	if frame["root"] != _line_roots.get(seat):
		_line_roots[seat] = frame["root"]
		_has_lines[seat] = false
	var on: bool = settings.value(LINES)
	if on == _has_lines[seat]:
		return
	_has_lines[seat] = on
	if not on:
		views.remove_track_decals(frame, LINES)
		return
	if _lines == null or not is_same(frame["track_drawings"], _lined):
		_lined = frame["track_drawings"]
		_lines = _lines_script.new(_lined, frame["palette"])
	views.add_track_decals(frame, LINES, _lines.decals)


## The view's pixel angle, from the camera and the viewport that draw it.
func _set_pixel(frame: Dictionary) -> void:
	var camera: Camera3D = frame["camera"]
	var height: float = camera.get_viewport().get_visible_rect().size.y
	var angle: float = 2.0 / (camera.get_camera_projection()[1][1] * height)
	var seat: int = frame["seat"]
	if angle == _angles.get(seat):
		return
	_angles[seat] = angle
	if not views.set_shader_global(_surface.pixel_name(seat), angle) and not _warned:
		_warned = true
		log_warning("the pixel angle global was refused: the shapes may not fade")


## Tells the shader where a new track's lakes are.
func _set_lakes(drawings: Array) -> void:
	if _looks.is_empty() or is_same(drawings, _drawings):
		return
	_drawings = drawings
	var tiles: Array[Vector4i] = _surface.lake_tiles(drawings)
	for index in tiles.size():
		views.set_shader_global(_surface.lake_name(index), tiles[index])
