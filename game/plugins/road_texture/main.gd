extends StuntsPlugin
## Road texture plugin: grain on the asphalt faces of the track, through the
## track surface step (views.set_track_surface).

var _surface: GDScript
var _warned := false


func _plugin_loaded() -> void:
	_surface = files.load_script("surface.gd")
	if _surface == null:
		fail("its surface script did not load")
		return
	for seat: int in _surface.SEATS:
		var added := views.add_shader_global(_surface.pixel_name(seat),
				RenderingServer.GLOBAL_VAR_TYPE_FLOAT, _surface.START_PIXEL)
		if not added:
			log_warning("a shader global was refused: no road texture")
			return
	if not views.set_track_surface({"code": _surface.code()}):
		log_warning("another plugin textures the track: no road texture")


func _race_frame(frame: Dictionary) -> void:
	_set_pixel(frame)


func _seat_frame(frame: Dictionary) -> void:
	_set_pixel(frame)


## The view's pixel angle, from the camera and the viewport that draw it.
func _set_pixel(frame: Dictionary) -> void:
	var camera: Camera3D = frame["camera"]
	var height := camera.get_viewport().get_visible_rect().size.y
	var angle := 2.0 / (camera.get_camera_projection()[1][1] * height)
	if not views.set_shader_global(_surface.pixel_name(frame["seat"]), angle) and not _warned:
		_warned = true
		log_warning("the pixel angle global was refused: the grain may not fade")
