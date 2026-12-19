extends StuntsPlugin
## Textures plugin: textures on the track's faces, each an option, through
## the track surface step (views.set_track_surface).

var _surface: GDScript
## The surface step's GLSL, "" until it can draw.
var _code := ""
var _warned := false
## Per seat, the pixel angle its shader global holds.
var _angles := {}


func _plugin_loaded() -> void:
	_surface = files.load_script("surface.gd")
	if _surface == null:
		fail("its surface script did not load")
		return
	var image: Image = _surface.noise_image()
	if not _add_globals(image):
		log_warning("a shader global was refused: no textures")
		return
	_code = _surface.code(image)
	_take_surface()


func _setting_changed(_key: String, _value: Variant) -> void:
	_take_surface()


## Draws the textures that are on, and lets the track go with none.
func _take_surface() -> void:
	if _code.is_empty():
		return
	if not views.set_track_surface({"code": _code} if settings.value("road") else {}):
		log_warning("another plugin textures the track: no textures")


## False when the views refused one of the globals.
func _add_globals(image: Image) -> bool:
	if not views.add_shader_global(_surface.NOISE, RenderingServer.GLOBAL_VAR_TYPE_SAMPLER2D, ImageTexture.create_from_image(image)):
		return false
	for seat: int in _surface.SEATS:
		if not views.add_shader_global(_surface.pixel_name(seat), RenderingServer.GLOBAL_VAR_TYPE_FLOAT, _surface.START_PIXEL):
			return false
		_angles[seat] = _surface.START_PIXEL
	return true


func _race_frame(frame: Dictionary) -> void:
	_set_pixel(frame)


func _seat_frame(frame: Dictionary) -> void:
	_set_pixel(frame)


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
		log_warning("the pixel angle global was refused: the flecks may not fade")
